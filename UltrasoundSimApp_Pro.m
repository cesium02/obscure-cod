classdef UltrasoundSimApp_Pro < matlab.apps.AppBase
% UltrasoundSimApp_Pro — 초음파 팬텀 시뮬레이션 PRO (최종 완성본)
% =========================================================================
% [주요 기능]
% • 9가지 재료 라이브러리 + 5가지 타겟 인체조직
% • 3-재료 혼합 비율 최적화 (fmincon 또는 Grid Search)
% • k-Wave 기반 2D 음향장 시뮬레이션
% • 2가지 압력장 시각화 모드: Line Profile / Full-field (2-pass)
% • -6dB 빔폭 자동 계산
% • 주파수 의존 감쇠 (alpha_power) 조정 가능
% • 결과 내보내기 (.mat + PNG 그림)
%
% [사용 방법]
% 1. 소스 파라미터 설정 (주파수, 사이클, Alpha Power)
% 2. 타겟 조직 선택 → Optimize Ratios (선택사항)
% 3. 재료 혼합 비율 조정
% 4. Run Simulation
% 5. Export Results (선택사항)
% =========================================================================

    %% ==================== Public UI Components ==========================
    properties (Access = public)
        UIFigure                 matlab.ui.Figure
        GridLayout               matlab.ui.container.GridLayout
        
        % Left Panel
        LeftPanel                matlab.ui.container.Panel
        SourcePropertiesLabel    matlab.ui.control.Label
        CenterFrequencyMHzEditFieldLabel matlab.ui.control.Label
        CenterFrequencyMHzEditField matlab.ui.control.NumericEditField
        CyclesEditFieldLabel     matlab.ui.control.Label
        CyclesEditField          matlab.ui.control.NumericEditField
        AlphaPowerLabel          matlab.ui.control.Label
        AlphaPowerEditField      matlab.ui.control.NumericEditField
        
        OptimizationLabel        matlab.ui.control.Label
        TargetTissueDropDownLabel matlab.ui.control.Label
        TargetTissueDropDown     matlab.ui.control.DropDown
        OptimizeRatioButton      matlab.ui.control.Button
        
        MaterialCombinationLabel matlab.ui.control.Label
        Base1DropDownLabel       matlab.ui.control.Label
        Base1DropDown            matlab.ui.control.DropDown
        Ratio1SliderLabel        matlab.ui.control.Label
        Ratio1Slider             matlab.ui.control.Slider
        Base2DropDownLabel       matlab.ui.control.Label
        Base2DropDown            matlab.ui.control.DropDown
        Ratio2SliderLabel        matlab.ui.control.Label
        Ratio2Slider             matlab.ui.control.Slider
        ScattererDropDownLabel   matlab.ui.control.Label
        ScattererDropDown        matlab.ui.control.DropDown
        Ratio3SliderLabel        matlab.ui.control.Label
        Ratio3Slider             matlab.ui.control.Slider
        
        OptionsLabel             matlab.ui.control.Label
        FullFieldCheckBox        matlab.ui.control.CheckBox
        SaveFiguresCheckBox      matlab.ui.control.CheckBox
        
        % Middle Panel
        MiddlePanel              matlab.ui.container.Panel
        RunSimulationButton      matlab.ui.control.Button
        ExportResultsButton      matlab.ui.control.Button
        StatusLabel              matlab.ui.control.Label
        StatusLamp               matlab.ui.control.Lamp
        BeamwidthLabel           matlab.ui.control.Label
        
        % Right Panel
        RightPanel               matlab.ui.container.Panel
        ResultsTextArea          matlab.ui.control.TextArea
        OutputTabGroup           matlab.ui.container.TabGroup
        SignalTab                matlab.ui.container.Tab
        SignalAxes               matlab.ui.control.UIAxes
        MaxPressureTab           matlab.ui.container.Tab
        MaxPressureAxes          matlab.ui.control.UIAxes
        MediumSetupTab           matlab.ui.container.Tab
        MediumAxes               matlab.ui.control.UIAxes
    end

    %% ==================== Private Data & State ==========================
    properties (Access = private)
        % 재료 라이브러리 [c: m/s, rho: kg/m³, alpha: dB/(cm·MHz)]
        Materials = struct(...
            'Water',          struct('c', 1500, 'rho', 1000, 'alpha', 0.0022), ...
            'Agar',           struct('c', 1515, 'rho', 1020, 'alpha', 0.20), ...
            'Glycerin',       struct('c', 1904, 'rho', 1261, 'alpha', 0.50), ...
            'PVA',            struct('c', 1530, 'rho', 1050, 'alpha', 0.25), ...
            'Silicone',       struct('c', 1050, 'rho',  970, 'alpha', 0.40), ...
            'Urethane',       struct('c', 1480, 'rho', 1020, 'alpha', 0.70), ...
            'GlassBeads',     struct('c', 5900, 'rho', 2400, 'alpha', 0.05), ...
            'Graphite',       struct('c', 2300, 'rho', 2200, 'alpha', 2.50), ...
            'BariumTitanate', struct('c', 5500, 'rho', 5850, 'alpha', 0.10) ...
        );
        
        % 타겟 인체조직 라이브러리
        Targets = struct(...
            'HumanLiver',   struct('c', 1570, 'rho', 1060, 'alpha', 0.60), ...
            'BreastFat',    struct('c', 1450, 'rho',  950, 'alpha', 0.60), ...
            'BreastGland',  struct('c', 1550, 'rho', 1040, 'alpha', 0.90), ...
            'KidneyCortex', struct('c', 1560, 'rho', 1040, 'alpha', 1.00), ...
            'Muscle',       struct('c', 1580, 'rho', 1070, 'alpha', 1.30) ...
        );
        
        % 시뮬레이션 결과 저장
        LastSimulationResults = struct()
    end

    %% ======================== Lifecycle =================================
    methods (Access = private)
        
        function startupFcn(app)
            % k-Wave 툴박스 확인
            if ~exist('kWaveGrid', 'file')
                uialert(app.UIFigure, ...
                    'k-Wave toolbox not found. Please install from http://www.k-wave.org/', ...
                    'Missing Toolbox');
                app.RunSimulationButton.Enable = 'off';
                app.OptimizeRatioButton.Enable = 'off';
                return;
            end
            
            % 드롭다운 메뉴 초기화
            material_names = fieldnames(app.Materials);
            target_names = fieldnames(app.Targets);
            
            app.Base1DropDown.Items = material_names;
            app.Base2DropDown.Items = material_names;
            app.ScattererDropDown.Items = material_names;
            app.TargetTissueDropDown.Items = target_names;
            
            % 기본값 설정
            app.Base1DropDown.Value = 'Agar';
            app.Base2DropDown.Value = 'Water';
            app.ScattererDropDown.Value = 'GlassBeads';
            app.TargetTissueDropDown.Value = 'HumanLiver';
            app.AlphaPowerEditField.Value = 1.1;  % 1.0 피하기
            app.FullFieldCheckBox.Value = false;
            app.SaveFiguresCheckBox.Value = true;
            
            % UI 초기화
            app.updateRatioDisplay();
            app.StatusLabel.Text = 'Ready';
            app.StatusLamp.Color = [0.5 0.5 0.5];
            app.ExportResultsButton.Enable = 'off';
            app.BeamwidthLabel.Text = '';
        end

        %% ================= UI Synchronization ===========================
        
        function updateRatioDisplay(app, ~)
            % 슬라이더 레이블을 현재 값으로 업데이트
            app.Ratio1SliderLabel.Text = sprintf('%s: %.1f%%', ...
                app.Base1DropDown.Value, app.Ratio1Slider.Value);
            app.Ratio2SliderLabel.Text = sprintf('%s: %.1f%%', ...
                app.Base2DropDown.Value, app.Ratio2Slider.Value);
            app.Ratio3SliderLabel.Text = sprintf('%s: %.1f%%', ...
                app.ScattererDropDown.Value, app.Ratio3Slider.Value);
        end
        
        function materialDropDownChanged(app, ~)
            % 재료 변경 시 레이블 업데이트
            app.updateRatioDisplay();
        end

        %% ================= Physics Calculations =========================
        
        function [c_eff, rho_eff, alpha_eff] = calculateEffectiveProperties(~, r1, r2, r3, mat1, mat2, mat3)
            % 유효 물성치 계산
            % r1, r2, r3: 비율 (0~1)
            % mat1, mat2, mat3: 재료 구조체
            
            % 밀도: 가중 평균
            rho_eff = r1*mat1.rho + r2*mat2.rho + r3*mat3.rho;
            
            % 음속: Wood's Equation (체적탄성계수의 역수 가중평균)
            K_inv = r1/(mat1.rho * mat1.c^2) + ...
                    r2/(mat2.rho * mat2.c^2) + ...
                    r3/(mat3.rho * mat3.c^2);
            c_eff = sqrt(1 / (rho_eff * K_inv));
            
            % 감쇠계수: 가중 평균 (1차 근사)
            alpha_eff = r1*mat1.alpha + r2*mat2.alpha + r3*mat3.alpha;
        end
        
        function err = computeError(app, r1, r2, r3, mat1, mat2, mat3, target)
            % 최적화를 위한 오차 함수
            [c_eff, rho_eff, alpha_eff] = ...
                app.calculateEffectiveProperties(r1, r2, r3, mat1, mat2, mat3);
            
            % 정규화된 제곱 오차의 합
            err = ((c_eff - target.c) / target.c)^2 + ...
                  ((rho_eff - target.rho) / target.rho)^2 + ...
                  ((alpha_eff - target.alpha) / target.alpha)^2;
        end
        
        function bw_mm = computeMinus6dBBeamwidth(~, y_mm, pmax_line)
            % -6dB 빔폭 계산 (압력 기준)
            % y_mm: y 좌표 벡터 [mm]
            % pmax_line: 최대 압력 프로파일 [Pa]
            
            if isempty(pmax_line) || numel(pmax_line) < 3
                bw_mm = NaN;
                return;
            end
            
            p = pmax_line(:);
            y = y_mm(:);
            
            if numel(p) ~= numel(y)
                bw_mm = NaN;
                return;
            end
            
            % 피크 찾기
            [p0, idx0] = max(p);
            if p0 <= 0
                bw_mm = NaN;
                return;
            end
            
            % -6dB = 0.5 압력 (압력 단위)
            half = 0.5 * p0;
            
            % 좌측 반치점
            i_left = find(p(1:idx0) <= half, 1, 'last');
            if isempty(i_left)
                i_left = 1;
            end
            
            % 우측 반치점
            temp = find(p(idx0:end) <= half, 1, 'first');
            if isempty(temp)
                i_right = numel(p);
            else
                i_right = idx0 - 1 + temp;
            end
            
            if i_left >= idx0 || i_right <= idx0 || i_left == i_right
                bw_mm = NaN;
                return;
            end
            
            % 선형 보간으로 정확한 위치 계산
            try
                if i_left < numel(p)
                    yL = interp1(p([i_left, i_left+1]), y([i_left, i_left+1]), half, 'linear', 'extrap');
                else
                    yL = y(i_left);
                end
                
                if i_right > 1
                    yR = interp1(p([i_right-1, i_right]), y([i_right-1, i_right]), half, 'linear', 'extrap');
                else
                    yR = y(i_right);
                end
                
                bw_mm = abs(yR - yL);
            catch
                bw_mm = NaN;
            end
        end

        %% ================= Input Validation =============================
        
        function validateInputs(app)
            % 입력 파라미터 검증
            
            if app.CenterFrequencyMHzEditField.Value <= 0
                error('Center frequency must be positive');
            end
            
            if app.CyclesEditField.Value < 1
                error('Number of cycles must be at least 1');
            end
            
            if app.AlphaPowerEditField.Value < 0.8 || app.AlphaPowerEditField.Value > 2.0
                error('Alpha power must be within range [0.8, 2.0]');
            end
            
            % 동일 재료 사용 경고
            materials = {app.Base1DropDown.Value, ...
                        app.Base2DropDown.Value, ...
                        app.ScattererDropDown.Value};
            if numel(unique(materials)) < 3
                warning('Using the same material multiple times may give unexpected results');
            end
        end

        %% ================= Callback: Optimize ===========================
        
        function OptimizeRatioButtonPushed(app, ~)
            app.StatusLamp.Color = [1.0, 0.65, 0.0];  % Orange
            app.StatusLabel.Text = 'Optimizing...';
            app.OptimizeRatioButton.Enable = 'off';
            drawnow;
            
            try
                % 재료 및 타겟 정보
                mat1 = app.Materials.(app.Base1DropDown.Value);
                mat2 = app.Materials.(app.Base2DropDown.Value);
                mat3 = app.Materials.(app.ScattererDropDown.Value);
                target = app.Targets.(app.TargetTissueDropDown.Value);
                
                % 비용 함수
                costFcn = @(r) app.computeError(r(1), r(2), 1-r(1)-r(2), ...
                                                mat1, mat2, mat3, target);
                
                % fmincon 사용 가능 여부 확인
                useFmincon = exist('fmincon', 'file') == 2;
                
                if useFmincon
                    % fmincon 최적화
                    A = [1, 1];   % r1 + r2 <= 1
                    b = 1;
                    lb = [0, 0];
                    ub = [1, 1];
                    x0 = [0.5, 0.3];
                    
                    options = optimoptions('fmincon', 'Display', 'off', ...
                                          'Algorithm', 'sqp');
                    [x_opt, min_error] = fmincon(costFcn, x0, A, b, [], [], ...
                                                 lb, ub, [], options);
                    optimal_r = [x_opt(1), x_opt(2)];
                else
                    % Grid Search 폴백 (2% 간격)
                    rvals = 0:0.02:1;
                    bestCost = inf;
                    best_r = [0.8, 0.2];
                    
                    for r1 = rvals
                        for r2 = rvals
                            if r1 + r2 <= 1
                                r3 = 1 - r1 - r2;
                                cost = app.computeError(r1, r2, r3, ...
                                                       mat1, mat2, mat3, target);
                                if cost < bestCost
                                    bestCost = cost;
                                    best_r = [r1, r2];
                                end
                            end
                        end
                    end
                    optimal_r = best_r;
                    min_error = bestCost;
                end
                
                % 최적 비율을 슬라이더에 적용
                best_ratio = [optimal_r(1), optimal_r(2), 1-sum(optimal_r)] * 100;
                app.Ratio1Slider.Value = best_ratio(1);
                app.Ratio2Slider.Value = best_ratio(2);
                app.Ratio3Slider.Value = best_ratio(3);
                app.updateRatioDisplay();
                
                % 최적화 결과 계산
                [c_opt, rho_opt, alpha_opt] = app.calculateEffectiveProperties(...
                    optimal_r(1), optimal_r(2), 1-sum(optimal_r), mat1, mat2, mat3);
                
                % 결과 메시지
                msg = sprintf([ ...
                    '=== Optimization Complete ===\n' ...
                    'Target: %s\n' ...
                    'Method: %s\n' ...
                    'Optimal Ratios: %.1f%% / %.1f%% / %.1f%%\n\n' ...
                    'Optimized Properties:\n' ...
                    '  Sound Speed:  %.2f m/s  (Target: %.2f m/s)\n' ...
                    '  Density:      %.2f kg/m³ (Target: %.2f kg/m³)\n' ...
                    '  Attenuation:  %.3f dB/(cm·MHz) (Target: %.3f dB/(cm·MHz))\n\n' ...
                    'Total Error: %.6f'], ...
                    app.TargetTissueDropDown.Value, ...
                    ternary(useFmincon, 'fmincon', 'Grid Search'), ...
                    best_ratio(1), best_ratio(2), best_ratio(3), ...
                    c_opt, target.c, rho_opt, target.rho, ...
                    alpha_opt, target.alpha, min_error);
                
                app.ResultsTextArea.Value = msg;
                app.StatusLamp.Color = [0.0, 1.0, 0.0];  % Green
                app.StatusLabel.Text = 'Optimization Complete';
                
            catch ME
                app.StatusLamp.Color = [1.0, 0.0, 0.0];  % Red
                app.StatusLabel.Text = 'Optimization Error';
                uialert(app.UIFigure, ME.message, 'Optimization Error');
            end
            
            app.OptimizeRatioButton.Enable = 'on';
        end

        %% ================= Callback: Simulation =========================
        
        function RunSimulationButtonPushed(app, ~)
            app.StatusLamp.Color = [1.0, 0.65, 0.0];  % Orange
            app.StatusLabel.Text = 'Simulating...';
            app.RunSimulationButton.Enable = 'off';
            app.OptimizeRatioButton.Enable = 'off';
            drawnow;
            
            progressDlg = uiprogressdlg(app.UIFigure, ...
                'Title', 'Running Simulation', ...
                'Message', 'Initializing...', ...
                'Indeterminate', 'on');
            
            try
                %% --- 1. 입력 검증 ---
                app.validateInputs();
                
                %% --- 2. 유효 물성치 계산 ---
                progressDlg.Message = 'Calculating effective properties...';
                
                mat1 = app.Materials.(app.Base1DropDown.Value);
                mat2 = app.Materials.(app.Base2DropDown.Value);
                mat3 = app.Materials.(app.ScattererDropDown.Value);
                
                total_ratio = app.Ratio1Slider.Value + ...
                             app.Ratio2Slider.Value + ...
                             app.Ratio3Slider.Value;
                if total_ratio == 0
                    error('Ratios cannot all be zero');
                end
                
                r1 = app.Ratio1Slider.Value / total_ratio;
                r2 = app.Ratio2Slider.Value / total_ratio;
                r3 = app.Ratio3Slider.Value / total_ratio;
                
                [c_phantom, rho_phantom, alpha_phantom] = ...
                    app.calculateEffectiveProperties(r1, r2, r3, mat1, mat2, mat3);
                
                %% --- 3. k-Wave 그리드 설정 ---
                progressDlg.Message = 'Setting up k-Wave grid...';
                
                % 격자 파라미터
                dx = 0.1e-3;  % 0.1 mm
                Nx = 512;
                Ny = 256;
                kgrid = kWaveGrid(Nx, dx, Ny, dx);
                
                % 배경 매질 (물)
                c_water = 1500;
                rho_water = 1000;
                alpha_water = 0.0022;
                
                % 매질 초기화
                medium.sound_speed = c_water * ones(Nx, Ny);
                medium.density = rho_water * ones(Nx, Ny);
                medium.alpha_coeff = alpha_water * ones(Nx, Ny);
                
                % Alpha power 설정 (k-Wave 제약: 정확히 1.0이면 안됨)
                alpha_power_input = app.AlphaPowerEditField.Value;
                if abs(alpha_power_input - 1.0) < 0.001
                    medium.alpha_power = 1.0;
                    medium.alpha_mode = 'no_dispersion';
                else
                    medium.alpha_power = alpha_power_input;
                end
                
                % 팬텀 영역 설정 (중앙 사각형)
                phantom_width = 80;
                phantom_height = 160;
                px_start = round(Nx/2) - round(phantom_width/2);
                py_start = round(Ny/2) - round(phantom_height/2);
                
                medium.sound_speed(px_start:px_start+phantom_width-1, ...
                                  py_start:py_start+phantom_height-1) = c_phantom;
                medium.density(px_start:px_start+phantom_width-1, ...
                              py_start:py_start+phantom_height-1) = rho_phantom;
                medium.alpha_coeff(px_start:px_start+phantom_width-1, ...
                                  py_start:py_start+phantom_height-1) = alpha_phantom;
                
                % 시간 그리드 (안정성을 위해 최대 음속 기반)
                c_ref = max(medium.sound_speed(:));
                CFL = 0.3;
                kgrid.makeTime(c_ref, CFL);
                
                % 소스/센서 위치
                x_src = 50;
                x_rcv = Nx - 50;
                
                % 필요한 시간 창 (전파 시간 + 여유)
                prop_dist = (x_rcv - x_src) * dx;
                t_window = 1.5 * (prop_dist / min(medium.sound_speed(:)));
                Nt_need = min(length(kgrid.t_array), ceil(t_window / kgrid.dt));
                kgrid.t_array = kgrid.t_array(1:Nt_need);
                
                %% --- 4. 소스 설정 ---
                progressDlg.Message = 'Configuring source...';
                
                source_f0 = app.CenterFrequencyMHzEditField.Value * 1e6;
                source_cycles = app.CyclesEditField.Value;
                
                source.p_mask = zeros(Nx, Ny);
                source.p_mask(x_src, 10:Ny-10) = 1;
                source.p = 1e6 * toneBurst(1/kgrid.dt, source_f0, source_cycles);
                
                %% --- 5. Pass 1: 라인 센서 시뮬레이션 ---
                progressDlg.Message = 'Running simulation (line profile)...';
                
                sensor_line.mask = zeros(Nx, Ny);
                sensor_line.mask(x_rcv, 10:Ny-10) = 1;
                sensor_line.record = {'p'};
                
                input_args = {'DataCast', 'single', 'PlotSim', false, 'PMLSize', 20};
                sensor_data_line = kspaceFirstOrder2D(kgrid, medium, source, ...
                                                     sensor_line, input_args{:});
                
                %% --- 6. 결과 시각화 ---
                
                % [Received Signal] 탭
                center_idx = round(size(sensor_data_line.p, 1) / 2);
                plot(app.SignalAxes, kgrid.t_array * 1e6, ...
                     sensor_data_line.p(center_idx, :), 'LineWidth', 1.5, 'Color', [0 0.4470 0.7410]);
                xlabel(app.SignalAxes, 'Time (µs)');
                ylabel(app.SignalAxes, 'Pressure (Pa)');
                title(app.SignalAxes, 'Received Signal at Center Sensor');
                grid(app.SignalAxes, 'on');
                
                % Y 좌표 (활성 센서)
                y_mm = kgrid.y_vec(10:Ny-10) * 1e3;
                
                % [Max Pressure] 탭: 모드 분기
                pmax_line = [];
                y_mm_for_bw = [];
                
                if app.FullFieldCheckBox.Value
                    % Pass 2: 전체 격자 p_max
                    progressDlg.Message = 'Computing full-field p_max (pass 2)...';
                    
                    sensor_full.mask = ones(Nx, Ny);
                    sensor_full.record = {'p_max'};
                    sensor_data_full = kspaceFirstOrder2D(kgrid, medium, source, ...
                                                         sensor_full, input_args{:});
                    pmax_map = reshape(sensor_data_full.p_max, Nx, Ny);
                    
                    imagesc(app.MaxPressureAxes, kgrid.y_vec*1e3, kgrid.x_vec*1e3, pmax_map);
                    xlabel(app.MaxPressureAxes, 'Y-position (mm)');
                    ylabel(app.MaxPressureAxes, 'X-position (mm)');
                    title(app.MaxPressureAxes, 'Maximum Acoustic Pressure Field');
                    axis(app.MaxPressureAxes, 'image');
                    colorbar(app.MaxPressureAxes);
                    colormap(app.MaxPressureAxes, 'hot');
                    
                    % 빔폭 계산용 라인 추출
                    pmax_line = pmax_map(x_rcv, :).';
                    y_mm_for_bw = kgrid.y_vec * 1e3;
                else
                    % 라인 프로파일 (시간신호 최대값)
                    p_line = sensor_data_line.p;
                    pmax_line = max(abs(p_line), [], 2);
                    y_mm_for_bw = y_mm;
                    
                    plot(app.MaxPressureAxes, y_mm, pmax_line, 'LineWidth', 1.5, 'Color', [0.8500 0.3250 0.0980]);
                    xlabel(app.MaxPressureAxes, 'Y-position (mm)');
                    ylabel(app.MaxPressureAxes, 'p_{max} (Pa)');
                    title(app.MaxPressureAxes, 'Beam Profile at Receiver Line');
                    grid(app.MaxPressureAxes, 'on');
                end
                
                % [Medium Setup] 탭
                imagesc(app.MediumAxes, kgrid.y_vec*1e3, kgrid.x_vec*1e3, medium.sound_speed);
                xlabel(app.MediumAxes, 'Y-position (mm)');
                ylabel(app.MediumAxes, 'X-position (mm)');
                title(app.MediumAxes, 'Sound Speed Distribution (m/s)');
                axis(app.MediumAxes, 'image');
                colorbar(app.MediumAxes);
                colormap(app.MediumAxes, 'jet');
                
                %% --- 7. -6dB 빔폭 계산 ---
                if ~isempty(pmax_line) && ~isempty(y_mm_for_bw)
                    bw6 = app.computeMinus6dBBeamwidth(y_mm_for_bw, pmax_line);
                else
                    bw6 = NaN;
                end
                
                if isnan(bw6)
                    app.BeamwidthLabel.Text = 'Beamwidth (-6 dB): N/A';
                    bw_text = 'N/A';
                else
                    app.BeamwidthLabel.Text = sprintf('Beamwidth (-6 dB): %.2f mm', bw6);
                    bw_text = sprintf('%.2f mm', bw6);
                end
                
                %% --- 8. 텍스트 결과 ---
                target = app.Targets.(app.TargetTissueDropDown.Value);
                
                if isfield(medium, 'alpha_mode') && strcmp(medium.alpha_mode, 'no_dispersion')
                    alpha_mode_text = ' (no dispersion)';
                else
                    alpha_mode_text = '';
                end
                
                results_text = sprintf([ ...
                    '╔══════════════════════════════════════════╗\n' ...
                    '║     SIMULATION COMPLETE                  ║\n' ...
                    '╚══════════════════════════════════════════╝\n\n' ...
                    '◆ Source Parameters\n' ...
                    '  • Frequency: %.2f MHz\n' ...
                    '  • Cycles: %d\n' ...
                    '  • Alpha Power: %.2f%s\n' ...
                    '  • Full-field: %s\n\n' ...
                    '◆ Phantom Composition\n' ...
                    '  • %s: %.1f%%\n' ...
                    '  • %s: %.1f%%\n' ...
                    '  • %s: %.1f%%\n\n' ...
                    '◆ Effective Properties\n' ...
                    '  • Sound Speed: %.2f m/s\n' ...
                    '  • Density: %.2f kg/m³\n' ...
                    '  • Attenuation: %.3f dB/(cm·MHz)\n\n' ...
                    '◆ Comparison to Target: %s\n' ...
                    '  • Sound Speed Error: %.2f%%\n' ...
                    '  • Density Error: %.2f%%\n' ...
                    '  • Attenuation Error: %.2f%%\n\n' ...
                    '◆ Beam Characteristics\n' ...
                    '  • Beamwidth (-6 dB): %s\n'], ...
                    app.CenterFrequencyMHzEditField.Value, app.CyclesEditField.Value, ...
                    medium.alpha_power, alpha_mode_text, ...
                    ternary(app.FullFieldCheckBox.Value, 'Yes', 'No'), ...
                    app.Base1DropDown.Value, r1*100, ...
                    app.Base2DropDown.Value, r2*100, ...
                    app.ScattererDropDown.Value, r3*100, ...
                    c_phantom, rho_phantom, alpha_phantom, ...
                    app.TargetTissueDropDown.Value, ...
                    abs(c_phantom - target.c) / target.c * 100, ...
                    abs(rho_phantom - target.rho) / target.rho * 100, ...
                    abs(alpha_phantom - target.alpha) / target.alpha * 100, ...
                    bw_text);
                
                app.ResultsTextArea.Value = results_text;
                
                %% --- 9. 결과 저장 ---
                app.LastSimulationResults.phantom_properties = ...
                    struct('c', c_phantom, 'rho', rho_phantom, 'alpha', alpha_phantom);
                app.LastSimulationResults.kgrid = kgrid;
                app.LastSimulationResults.medium = medium;
                app.LastSimulationResults.sensor_line = sensor_data_line;
                
                if app.FullFieldCheckBox.Value && exist('pmax_map', 'var')
                    app.LastSimulationResults.pmax_map = pmax_map;
                end
                
                if isfield(medium, 'alpha_mode')
                    alpha_mode_save = medium.alpha_mode;
                else
                    alpha_mode_save = 'default';
                end
                
                app.LastSimulationResults.parameters = struct(...
                    'frequency_MHz', app.CenterFrequencyMHzEditField.Value, ...
                    'cycles', app.CyclesEditField.Value, ...
                    'alpha_power', medium.alpha_power, ...
                    'alpha_mode', alpha_mode_save, ...
                    'ratios', [r1, r2, r3], ...
                    'materials', {{app.Base1DropDown.Value, ...
                                  app.Base2DropDown.Value, ...
                                  app.ScattererDropDown.Value}}, ...
                    'target', app.TargetTissueDropDown.Value, ...
                    'full_field', app.FullFieldCheckBox.Value, ...
                    'beamwidth_mm', bw6);
                
                %% --- 10. UI 상태 업데이트 ---
                app.StatusLamp.Color = [0.0, 1.0, 0.0];  % Green
                app.StatusLabel.Text = 'Simulation Complete';
                app.RunSimulationButton.Enable = 'on';
                app.OptimizeRatioButton.Enable = 'on';
                app.ExportResultsButton.Enable = 'on';
                
                close(progressDlg);
                
            catch ME
                close(progressDlg);
                app.StatusLamp.Color = [1.0, 0.0, 0.0];  % Red
                app.StatusLabel.Text = 'Error!';
                app.RunSimulationButton.Enable = 'on';
                app.OptimizeRatioButton.Enable = 'on';
                app.ResultsTextArea.Value = sprintf('ERROR: %s\n\n%s', ...
                    ME.message, getReport(ME));
                uialert(app.UIFigure, ME.message, 'Simulation Error');
            end
        end

        %% ================= Callback: Export =============================
        
        function ExportResultsButtonPushed(app, ~)
            if isempty(fieldnames(app.LastSimulationResults))
                uialert(app.UIFigure, ...
                    'No simulation results to export. Please run a simulation first.', ...
                    'No Results');
                return;
            end
            
            [file, path] = uiputfile('*.mat', 'Save Simulation Results');
            if isequal(file, 0)
                return;
            end
            
            try
                % MAT 파일 저장
                results = app.LastSimulationResults;
                save(fullfile(path, file), 'results', '-v7.3');
                
                % 그림 저장 (옵션)
                if app.SaveFiguresCheckBox.Value
                    try
                        [~, basename, ~] = fileparts(file);
                        
                        exportgraphics(app.SignalAxes, ...
                            fullfile(path, [basename, '_signal.png']), 'Resolution', 300);
                        exportgraphics(app.MaxPressureAxes, ...
                            fullfile(path, [basename, '_pressure.png']), 'Resolution', 300);
                        exportgraphics(app.MediumAxes, ...
                            fullfile(path, [basename, '_medium.png']), 'Resolution', 300);
                    catch
                        warning('Figure export failed (requires MATLAB R2020a or later)');
                    end
                end
                
                uialert(app.UIFigure, ...
                    sprintf('Results saved successfully to:\n%s', fullfile(path, file)), ...
                    'Export Complete');
                
            catch ME
                uialert(app.UIFigure, ...
                    sprintf('Failed to save results:\n%s', ME.message), ...
                    'Export Error');
            end
        end
        
    end

    %% ==================== App Construction ==============================
    methods (Access = public)
        
        function app = UltrasoundSimApp_Pro
            % 앱 생성자
            createComponents(app);
            registerApp(app, app.UIFigure);
            runStartupFcn(app, @startupFcn);
            
            if nargout == 0
                clear app;
            end
        end
        
        function delete(app)
            % 앱 소멸자
            delete(app.UIFigure);
        end
        
    end

    %% ==================== UI Creation ===================================
    methods (Access = private)
        
        function createComponents(app)
            
            %% Figure
            app.UIFigure = uifigure('Visible', 'off');
            app.UIFigure.Position = [100 100 1500 850];
            app.UIFigure.Name = 'Ultrasound Phantom Simulation PRO';
            app.UIFigure.Resize = 'on';
            
            %% Main Grid Layout
            app.GridLayout = uigridlayout(app.UIFigure, [1 3]);
            app.GridLayout.ColumnWidth = {350, 200, '1x'};
            app.GridLayout.RowHeight = {'1x'};
            
            %% ========== LEFT PANEL ==========
            app.LeftPanel = uipanel(app.GridLayout);
            app.LeftPanel.Title = '⚙ Input Parameters';
            app.LeftPanel.Layout.Row = 1;
            app.LeftPanel.Layout.Column = 1;
            app.LeftPanel.FontWeight = 'bold';
            app.LeftPanel.FontSize = 13;
            
            leftGrid = uigridlayout(app.LeftPanel, [40 2]);
            leftGrid.RowHeight = repmat({25}, 1, 40);
            leftGrid.ColumnWidth = {'1.3x', '1.7x'};
            leftGrid.Padding = [15 10 15 10];
            leftGrid.RowSpacing = 3;
            
            r = 1;
            
            % --- Source Properties ---
            app.SourcePropertiesLabel = uilabel(leftGrid);
            app.SourcePropertiesLabel.Text = '▼ Source Properties';
            app.SourcePropertiesLabel.FontWeight = 'bold';
            app.SourcePropertiesLabel.FontColor = [0 0.4470 0.7410];
            app.SourcePropertiesLabel.Layout.Row = r;
            app.SourcePropertiesLabel.Layout.Column = [1 2];
            r = r + 1;
            
            app.CenterFrequencyMHzEditFieldLabel = uilabel(leftGrid);
            app.CenterFrequencyMHzEditFieldLabel.Text = 'Frequency (MHz):';
            app.CenterFrequencyMHzEditFieldLabel.Layout.Row = r;
            app.CenterFrequencyMHzEditFieldLabel.Layout.Column = 1;
            
            app.CenterFrequencyMHzEditField = uieditfield(leftGrid, 'numeric');
            app.CenterFrequencyMHzEditField.Value = 5.0;
            app.CenterFrequencyMHzEditField.Limits = [0.1 20];
            app.CenterFrequencyMHzEditField.Layout.Row = r;
            app.CenterFrequencyMHzEditField.Layout.Column = 2;
            r = r + 1;
            
            app.CyclesEditFieldLabel = uilabel(leftGrid);
            app.CyclesEditFieldLabel.Text = 'Cycles:';
            app.CyclesEditFieldLabel.Layout.Row = r;
            app.CyclesEditFieldLabel.Layout.Column = 1;
            
            app.CyclesEditField = uieditfield(leftGrid, 'numeric');
            app.CyclesEditField.Value = 3;
            app.CyclesEditField.Limits = [1 20];
            app.CyclesEditField.RoundFractionalValues = 'on';
            app.CyclesEditField.Layout.Row = r;
            app.CyclesEditField.Layout.Column = 2;
            r = r + 1;
            
            app.AlphaPowerLabel = uilabel(leftGrid);
            app.AlphaPowerLabel.Text = 'Alpha Power (y):';
            app.AlphaPowerLabel.Layout.Row = r;
            app.AlphaPowerLabel.Layout.Column = 1;
            app.AlphaPowerLabel.Tooltip = 'Frequency dependence: α = α₀·f^y';
            
            app.AlphaPowerEditField = uieditfield(leftGrid, 'numeric');
            app.AlphaPowerEditField.Value = 1.1;
            app.AlphaPowerEditField.Limits = [0.8 2.0];
            app.AlphaPowerEditField.Layout.Row = r;
            app.AlphaPowerEditField.Layout.Column = 2;
            r = r + 2;
            
            % --- Optimization ---
            app.OptimizationLabel = uilabel(leftGrid);
            app.OptimizationLabel.Text = '▼ Optimization';
            app.OptimizationLabel.FontWeight = 'bold';
            app.OptimizationLabel.FontColor = [0 0.4470 0.7410];
            app.OptimizationLabel.Layout.Row = r;
            app.OptimizationLabel.Layout.Column = [1 2];
            r = r + 1;
            
            app.TargetTissueDropDownLabel = uilabel(leftGrid);
            app.TargetTissueDropDownLabel.Text = 'Target Tissue:';
            app.TargetTissueDropDownLabel.Layout.Row = r;
            app.TargetTissueDropDownLabel.Layout.Column = 1;
            
            app.TargetTissueDropDown = uidropdown(leftGrid);
            app.TargetTissueDropDown.Layout.Row = r;
            app.TargetTissueDropDown.Layout.Column = 2;
            r = r + 1;
            
            app.OptimizeRatioButton = uibutton(leftGrid);
            app.OptimizeRatioButton.Text = '🔍 Optimize Ratios';
            app.OptimizeRatioButton.FontSize = 13;
            app.OptimizeRatioButton.FontWeight = 'bold';
            app.OptimizeRatioButton.BackgroundColor = [0.9 0.95 1.0];
            app.OptimizeRatioButton.Layout.Row = r;
            app.OptimizeRatioButton.Layout.Column = [1 2];
            app.OptimizeRatioButton.ButtonPushedFcn = createCallbackFcn(app, @OptimizeRatioButtonPushed, true);
            r = r + 2;
            
            % --- Material Combination ---
            app.MaterialCombinationLabel = uilabel(leftGrid);
            app.MaterialCombinationLabel.Text = '▼ Material Combination';
            app.MaterialCombinationLabel.FontWeight = 'bold';
            app.MaterialCombinationLabel.FontColor = [0 0.4470 0.7410];
            app.MaterialCombinationLabel.Layout.Row = r;
            app.MaterialCombinationLabel.Layout.Column = [1 2];
            r = r + 1;
            
            % Base Material 1
            app.Base1DropDownLabel = uilabel(leftGrid);
            app.Base1DropDownLabel.Text = 'Base Material 1:';
            app.Base1DropDownLabel.Layout.Row = r;
            app.Base1DropDownLabel.Layout.Column = 1;
            
            app.Base1DropDown = uidropdown(leftGrid);
            app.Base1DropDown.Layout.Row = r;
            app.Base1DropDown.Layout.Column = 2;
            app.Base1DropDown.ValueChangedFcn = createCallbackFcn(app, @materialDropDownChanged, true);
            r = r + 1;
            
            app.Ratio1SliderLabel = uilabel(leftGrid);
            app.Ratio1SliderLabel.Text = 'Ratio 1: 80.0%';
            app.Ratio1SliderLabel.Layout.Row = r;
            app.Ratio1SliderLabel.Layout.Column = [1 2];
            r = r + 1;
            
            app.Ratio1Slider = uislider(leftGrid);
            app.Ratio1Slider.Limits = [0 100];
            app.Ratio1Slider.Value = 80;
            app.Ratio1Slider.Layout.Row = r;
            app.Ratio1Slider.Layout.Column = [1 2];
            app.Ratio1Slider.ValueChangedFcn = createCallbackFcn(app, @updateRatioDisplay, true);
            r = r + 1;
            
            % Base Material 2
            app.Base2DropDownLabel = uilabel(leftGrid);
            app.Base2DropDownLabel.Text = 'Base Material 2:';
            app.Base2DropDownLabel.Layout.Row = r;
            app.Base2DropDownLabel.Layout.Column = 1;
            
            app.Base2DropDown = uidropdown(leftGrid);
            app.Base2DropDown.Layout.Row = r;
            app.Base2DropDown.Layout.Column = 2;
            app.Base2DropDown.ValueChangedFcn = createCallbackFcn(app, @materialDropDownChanged, true);
            r = r + 1;
            
            app.Ratio2SliderLabel = uilabel(leftGrid);
            app.Ratio2SliderLabel.Text = 'Ratio 2: 20.0%';
            app.Ratio2SliderLabel.Layout.Row = r;
            app.Ratio2SliderLabel.Layout.Column = [1 2];
            r = r + 1;
            
            app.Ratio2Slider = uislider(leftGrid);
            app.Ratio2Slider.Limits = [0 100];
            app.Ratio2Slider.Value = 20;
            app.Ratio2Slider.Layout.Row = r;
            app.Ratio2Slider.Layout.Column = [1 2];
            app.Ratio2Slider.ValueChangedFcn = createCallbackFcn(app, @updateRatioDisplay, true);
            r = r + 1;
            
            % Scatterer
            app.ScattererDropDownLabel = uilabel(leftGrid);
            app.ScattererDropDownLabel.Text = 'Scatterer:';
            app.ScattererDropDownLabel.Layout.Row = r;
            app.ScattererDropDownLabel.Layout.Column = 1;
            
            app.ScattererDropDown = uidropdown(leftGrid);
            app.ScattererDropDown.Layout.Row = r;
            app.ScattererDropDown.Layout.Column = 2;
            app.ScattererDropDown.ValueChangedFcn = createCallbackFcn(app, @materialDropDownChanged, true);
            r = r + 1;
            
            app.Ratio3SliderLabel = uilabel(leftGrid);
            app.Ratio3SliderLabel.Text = 'Ratio 3: 0.0%';
            app.Ratio3SliderLabel.Layout.Row = r;
            app.Ratio3SliderLabel.Layout.Column = [1 2];
            r = r + 1;
            
            app.Ratio3Slider = uislider(leftGrid);
            app.Ratio3Slider.Limits = [0 100];
            app.Ratio3Slider.Value = 0;
            app.Ratio3Slider.Layout.Row = r;
            app.Ratio3Slider.Layout.Column = [1 2];
            app.Ratio3Slider.ValueChangedFcn = createCallbackFcn(app, @updateRatioDisplay, true);
            r = r + 2;
            
            % --- Options ---
            app.OptionsLabel = uilabel(leftGrid);
            app.OptionsLabel.Text = '▼ Options';
            app.OptionsLabel.FontWeight = 'bold';
            app.OptionsLabel.FontColor = [0 0.4470 0.7410];
            app.OptionsLabel.Layout.Row = r;
            app.OptionsLabel.Layout.Column = [1 2];
            r = r + 1;
            
            app.FullFieldCheckBox = uicheckbox(leftGrid);
            app.FullFieldCheckBox.Text = 'Full-field p_max (2-pass)';
            app.FullFieldCheckBox.Layout.Row = r;
            app.FullFieldCheckBox.Layout.Column = [1 2];
            r = r + 1;
            
            app.SaveFiguresCheckBox = uicheckbox(leftGrid);
            app.SaveFiguresCheckBox.Text = 'Export figures with results';
            app.SaveFiguresCheckBox.Layout.Row = r;
            app.SaveFiguresCheckBox.Layout.Column = [1 2];
            
            %% ========== MIDDLE PANEL ==========
            app.MiddlePanel = uipanel(app.GridLayout);
            app.MiddlePanel.Title = '🎮 Control';
            app.MiddlePanel.Layout.Row = 1;
            app.MiddlePanel.Layout.Column = 2;
            app.MiddlePanel.FontWeight = 'bold';
            app.MiddlePanel.FontSize = 13;
            
            midGrid = uigridlayout(app.MiddlePanel, [10 1]);
            midGrid.RowHeight = {60, 60, 20, 40, 30, 30, '1x', 40, 20, 20};
            midGrid.Padding = [15 10 15 10];
            
            app.RunSimulationButton = uibutton(midGrid, 'push');
            app.RunSimulationButton.Text = '▶ Run Simulation';
            app.RunSimulationButton.FontSize = 15;
            app.RunSimulationButton.FontWeight = 'bold';
            app.RunSimulationButton.BackgroundColor = [0.4660 0.6740 0.1880];
            app.RunSimulationButton.FontColor = [1 1 1];
            app.RunSimulationButton.Layout.Row = 1;
            app.RunSimulationButton.ButtonPushedFcn = createCallbackFcn(app, @RunSimulationButtonPushed, true);
            
            app.ExportResultsButton = uibutton(midGrid, 'push');
            app.ExportResultsButton.Text = '💾 Export Results';
            app.ExportResultsButton.FontSize = 14;
            app.ExportResultsButton.BackgroundColor = [0.8 0.8 0.8];
            app.ExportResultsButton.Layout.Row = 2;
            app.ExportResultsButton.ButtonPushedFcn = createCallbackFcn(app, @ExportResultsButtonPushed, true);
            
            statusLbl = uilabel(midGrid);
            statusLbl.Text = 'Status:';
            statusLbl.FontWeight = 'bold';
            statusLbl.Layout.Row = 3;
            
            app.StatusLamp = uilamp(midGrid);
            app.StatusLamp.Layout.Row = 4;
            
            app.StatusLabel = uilabel(midGrid);
            app.StatusLabel.Text = 'Ready';
            app.StatusLabel.HorizontalAlignment = 'center';
            app.StatusLabel.FontSize = 12;
            app.StatusLabel.Layout.Row = 5;
            
            app.BeamwidthLabel = uilabel(midGrid);
            app.BeamwidthLabel.Text = '';
            app.BeamwidthLabel.FontSize = 11;
            app.BeamwidthLabel.Layout.Row = 6;
            app.BeamwidthLabel.Tooltip = 'Beamwidth at -6 dB level';
            
            %% ========== RIGHT PANEL ==========
            app.RightPanel = uipanel(app.GridLayout);
            app.RightPanel.Title = '📊 Results & Visualization';
            app.RightPanel.Layout.Row = 1;
            app.RightPanel.Layout.Column = 3;
            app.RightPanel.FontWeight = 'bold';
            app.RightPanel.FontSize = 13;
            
            rightGrid = uigridlayout(app.RightPanel, [2 1]);
            rightGrid.RowHeight = {'1.5x', '1x'};
            rightGrid.Padding = [15 10 15 10];
            
            % Output Tabs
            app.OutputTabGroup = uitabgroup(rightGrid);
            app.OutputTabGroup.Layout.Row = 1;
            
            % Signal Tab
            app.SignalTab = uitab(app.OutputTabGroup);
            app.SignalTab.Title = '📈 Signal';
            app.SignalAxes = uiaxes(app.SignalTab);
            app.SignalAxes.Position = [20 20 700 420];
            title(app.SignalAxes, 'Received Signal');
            xlabel(app.SignalAxes, 'Time (µs)');
            ylabel(app.SignalAxes, 'Pressure (Pa)');
            grid(app.SignalAxes, 'on');
            
            % Max Pressure Tab
            app.MaxPressureTab = uitab(app.OutputTabGroup);
            app.MaxPressureTab.Title = '🔥 Pressure';
            app.MaxPressureAxes = uiaxes(app.MaxPressureTab);
            app.MaxPressureAxes.Position = [20 20 700 420];
            title(app.MaxPressureAxes, 'Maximum Pressure');
            
            % Medium Setup Tab
            app.MediumSetupTab = uitab(app.OutputTabGroup);
            app.MediumSetupTab.Title = '🗺 Medium';
            app.MediumAxes = uiaxes(app.MediumSetupTab);
            app.MediumAxes.Position = [20 20 700 420];
            title(app.MediumAxes, 'Sound Speed Map');
            
            % Results Text Area
            app.ResultsTextArea = uitextarea(rightGrid);
            app.ResultsTextArea.Layout.Row = 2;
            app.ResultsTextArea.Editable = 'off';
            app.ResultsTextArea.FontName = 'Consolas';
            app.ResultsTextArea.FontSize = 11;
            app.ResultsTextArea.Value = {'Simulation results will appear here...'};
            
            % Show Figure
            app.UIFigure.Visible = 'on';
        end
        
    end
end

%% ==================== Helper Function ===================================
function out = ternary(condition, true_val, false_val)
    % 삼항 연산자 유틸리티
    if condition
        out = true_val;
    else
        out = false_val;
    end
end