function albums_interactive_gui()
% ALBUMS_INTERACTIVE_GUI - Interactive MATLAB App for ALBuMS
%
% Provides graphical interface for:
%   - Machine parameter selection
%   - Real-time plotting
%   - Interactive parameter adjustment
%   - Result export
%
% Usage: albums_interactive_gui()
%
% Note: Requires MATLAB R2018b or later with App Designer
% For older MATLAB versions, use command-line interface instead

    % Create figure window
    f = figure('Name', 'ALBuMS Interactive - Longitudinal Beam Stability', ...
        'NumberTitle', 'off', ...
        'Position', [100, 100, 1400, 900], ...
        'MenuBar', 'none', ...
        'ToolBar', 'none');

    % Add title
    uicontrol('Style', 'text', 'Position', [20, 850, 900, 30], ...
        'String', 'ALBuMS Interactive - Longitudinal Beam Stability Analysis', ...
        'FontSize', 16, 'FontWeight', 'bold', ...
        'BackgroundColor', get(f, 'Color'));

    %% Panel 1: Machine Selection
    panel1 = uipanel(f, 'Title', 'Machine & Beam Parameters', ...
        'Position', [0.01, 0.65, 0.25, 0.30]);

    uicontrol(panel1, 'Style', 'text', 'String', 'Machine:', ...
        'Position', [10, 200, 100, 20]);
    machine_popup = uicontrol(panel1, 'Style', 'popup', ...
        'String', {'SOLEIL', 'SOLEIL II', 'ESRF-EBS', 'PETRA III', 'APS-II'}, ...
        'Position', [120, 200, 150, 25], ...
        'Callback', @(src, ~) update_beam_params(src, handles));

    uicontrol(panel1, 'Style', 'text', 'String', 'Beam Current [mA]:', ...
        'Position', [10, 160, 100, 20]);
    current_slider = uicontrol(panel1, 'Style', 'slider', ...
        'Min', 50, 'Max', 700, 'Value', 500, ...
        'Position', [120, 160, 150, 20], ...
        'Callback', @(src, ~) update_parameters(src, handles));
    current_text = uicontrol(panel1, 'Style', 'text', ...
        'Position', [280, 160, 60, 20], 'String', '500 mA');

    uicontrol(panel1, 'Style', 'text', 'String', 'HC Detuning [kHz]:', ...
        'Position', [10, 120, 100, 20]);
    detune_slider = uicontrol(panel1, 'Style', 'slider', ...
        'Min', 0, 'Max', 200, 'Value', 100, ...
        'Position', [120, 120, 150, 20], ...
        'Callback', @(src, ~) update_parameters(src, handles));
    detune_text = uicontrol(panel1, 'Style', 'text', ...
        'Position', [280, 120, 60, 20], 'String', '100 kHz');

    uicontrol(panel1, 'Style', 'pushbutton', 'String', 'Run Analysis', ...
        'Position', [10, 40, 260, 40], ...
        'FontSize', 12, 'FontWeight', 'bold', ...
        'BackgroundColor', [0.2, 0.8, 0.2], ...
        'Callback', @(src, ~) run_analysis(src, handles));

    %% Panel 2: Results Display
    panel2 = uipanel(f, 'Title', 'Results', ...
        'Position', [0.28, 0.65, 0.70, 0.30]);

    result_text = uicontrol(panel2, 'Style', 'text', ...
        'Position', [10, 10, 650, 250], ...
        'HorizontalAlignment', 'left', ...
        'FontSize', 10, 'FontFamily', 'monospaced', ...
        'String', 'Results will appear here...');

    %% Panel 3: Main Plotting Area
    panel3 = uipanel(f, 'Title', 'Analysis Plots', ...
        'Position', [0.01, 0.05, 0.98, 0.58]);

    axes_main = axes(panel3, 'Position', [0.08, 0.08, 0.88, 0.88]);

    %% Store handles
    handles = struct();
    handles.figure = f;
    handles.axes_main = axes_main;
    handles.machine_popup = machine_popup;
    handles.current_slider = current_slider;
    handles.current_text = current_text;
    handles.detune_slider = detune_slider;
    handles.detune_text = detune_text;
    handles.result_text = result_text;
    handles.panel3 = panel3;

    % Initial plot
    cla(axes_main);
    text(axes_main, 0.5, 0.5, 'Select parameters and click "Run Analysis"', ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
        'Units', 'normalized', 'FontSize', 14);

    % Make GUI non-blocking
    guidata(f, handles);

    fprintf('\n✓ Interactive GUI launched!\n');
    fprintf('Adjust parameters and click "Run Analysis"\n\n');
end

function update_beam_params(src, handles)
    % Update beam parameters when machine changes
    machine_names = get(src, 'String');
    machine_idx = get(src, 'Value');
    machine = machine_names{machine_idx};

    fprintf('Machine selected: %s\n', machine);
end

function update_parameters(src, handles)
    % Update display when sliders change
    current = get(handles.current_slider, 'Value');
    detune = get(handles.detune_slider, 'Value');

    set(handles.current_text, 'String', sprintf('%.0f mA', current));
    set(handles.detune_text, 'String', sprintf('%.0f kHz', detune));
end

function run_analysis(src, handles)
    % Run complete analysis with selected parameters

    % Get parameters
    machine_names = get(handles.machine_popup, 'String');
    machine_idx = get(handles.machine_popup, 'Value');
    machine = machine_names{machine_idx};

    current_mA = get(handles.current_slider, 'Value') / 1000;  % Convert to A
    detune_kHz = get(handles.detune_slider, 'Value') * 1000;   % Convert to Hz

    % Update status
    set(handles.result_text, 'String', ...
        sprintf('Analyzing: %s at %.0f mA, HC detuning = %.0f kHz...\n\nProcessing...', ...
        machine, current_mA*1000, detune_kHz/1000));
    drawnow;

    try
        % Create objects
        ring = RingParameters(lower(machine));
        beam = BeamParameters(ring.E0, current_mA);

        main = RFCavity('main', 'active', 'f_rf', 352e6, 'V_rf', 1.4e6);
        hc = RFCavity('harmonic', 'passive', 'f_rf', 352e6, 'm', 3);
        hc.detuning = detune_kHz;
        hc.compute_tuning_angle();

        % Quick Robinson analysis
        scan = struct('I_scan', [current_mA], 'detune_scan', detune_kHz);
        results = robinson_instability_analyzer(beam, ring, hc, scan);

        % Format results
        result_str = sprintf(...
            ['Machine: %s\n' ...
             'Beam Current: %.0f mA\n' ...
             'HC Detuning: %.0f kHz\n\n' ...
             'ROBINSON INSTABILITY\n' ...
             'S-mode growth rate: %.1f /s\n' ...
             'D-mode growth rate: %.1f /s\n\n' ...
             'STATUS:\n'], ...
            machine, current_mA*1000, detune_kHz/1000, ...
            results.omega_i_S(1), results.omega_i_D(1));

        if results.omega_i_S(1) < 0 && results.omega_i_D(1) < 0
            result_str = [result_str, '✓ STABLE (both modes)\n'];
        else
            if results.omega_i_S(1) > 0
                result_str = [result_str, '✗ S-mode UNSTABLE\n'];
            end
            if results.omega_i_D(1) > 0
                result_str = [result_str, '✗ D-mode UNSTABLE\n'];
            end
        end

        set(handles.result_text, 'String', result_str);

        % Plot Robinson map
        cla(handles.axes_main);
        scan_dense = struct('I_scan', linspace(0.1, 0.7, 30), ...
                           'detune_scan', linspace(0, 200e3, 50));
        results_map = robinson_instability_analyzer(beam, ring, hc, scan_dense);

        % Plot stability map
        imagesc(scan_dense.detune_scan/1e3, scan_dense.I_scan*1e3, ...
            results_map.omega_i_D, 'Parent', handles.axes_main);
        colorbar(handles.axes_main);
        xlabel(handles.axes_main, 'Detuning [kHz]');
        ylabel(handles.axes_main, 'Current [mA]');
        title(handles.axes_main, 'D-mode Robinson Growth Rate [1/s]');

        % Mark current operating point
        hold(handles.axes_main, 'on');
        plot(handles.axes_main, detune_kHz/1e3, current_mA*1000, ...
            'w*', 'MarkerSize', 15, 'LineWidth', 2);
        hold(handles.axes_main, 'off');

    catch ME
        set(handles.result_text, 'String', ...
            sprintf('ERROR: %s\n\nCheck parameters and try again.', ME.message));
    end
end
