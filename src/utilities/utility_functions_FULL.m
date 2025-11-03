function varargout = utility_functions(varargin)
    % UTILITY_FUNCTIONS - Helper functions library for ALBuMS MATLAB
    %
    % Collection of utility functions for beam dynamics calculations,
    % data processing, and visualization.
    %
    % Available functions:
    %   compute_bunch_parameters     - Calculate bunch statistics
    %   compute_momentum_compaction  - Calculate α_c from lattice
    %   compute_synchrotron_frequency- Calculate ω_s
    %   plot_bunch_distribution      - Visualize bunch profile
    %   plot_stability_map           - Create Robinson stability diagram
    %   validate_beam_parameters     - Check parameter validity
    %   interpolate_wake_potential   - Interpolate wake function
    %   compute_beam_loading_matrix  - Compute coupling matrix
    %   export_results_to_csv        - Save results to CSV
    %   load_machine_parameters      - Load machine from config file
    %
    % Usage:
    %   result = utility_functions('function_name', arg1, arg2, ...)
    %
    % Or call individual functions directly:
    %   bunch_stats = compute_bunch_parameters(beam, lambda, z)
    %
    % Author: ALBuMS Development Team
    % Date: October 2025
    % Version: 2.0.0

end

%% ===== MAIN UTILITY FUNCTIONS =====

function bunch_stats = compute_bunch_parameters(beam, lambda, z)
    % COMPUTE_BUNCH_PARAMETERS - Calculate bunch statistics
    %
    % Input:
    %   beam   - BeamParameters object
    %   lambda - Bunch distribution (normalized)
    %   z      - Longitudinal coordinate [m]
    %
    % Output:
    %   bunch_stats - Structure with:
    %     - length: Bunch length [m]
    %     - energy_spread: Energy spread [eV]
    %     - current: Bunch current [A]
    %     - skewness: Distribution skewness
    %     - kurtosis: Distribution kurtosis
    
    if nargin < 3 || isempty(z)
        z = linspace(-0.1, 0.1, length(lambda));
    end
    
    % Normalize distribution
    lambda_norm = lambda / (sum(lambda) * (z(2) - z(1)));
    
    % Mean position (should be ~0 for symmetric)
    z_mean = sum(z .* lambda_norm) * (z(2) - z(1));
    
    % RMS bunch length
    z_centered = z - z_mean;
    bunch_length_rms = sqrt(sum(z_centered.^2 .* lambda_norm) * (z(2) - z(1)));
    
    % Energy spread (from thermal energy)
    E_thermal = beam.sigma_delta0 * beam.E0;
    energy_spread_rms = sqrt(2) * E_thermal;  % From Gaussian approximation
    
    % Bunch current
    bunch_current = beam.get_bunch_current();
    
    % Higher moments (skewness, kurtosis)
    z_norm = z_centered / bunch_length_rms;
    m3 = sum(z_norm.^3 .* lambda_norm) * (z(2) - z(1));  % Skewness
    m4 = sum(z_norm.^4 .* lambda_norm) * (z(2) - z(1));  % Kurtosis
    
    bunch_stats.length = bunch_length_rms;
    bunch_stats.length_FWHM = 2 * sqrt(2*log(2)) * bunch_length_rms;
    bunch_stats.energy_spread = energy_spread_rms;
    bunch_stats.current = bunch_current;
    bunch_stats.skewness = m3;
    bunch_stats.kurtosis = m4 - 3;  % Excess kurtosis
    bunch_stats.z_mean = z_mean;
end

function alpha_c = compute_momentum_compaction(gamma_t)
    % COMPUTE_MOMENTUM_COMPACTION - Calculate α_c from transition energy
    %
    % Input:
    %   gamma_t - Transition energy [γ]
    %
    % Output:
    %   alpha_c - Momentum compaction factor
    %
    % Formula:
    %   α_c = 1 / γ_t²
    
    alpha_c = 1 / (gamma_t^2);
end

function omega_s = compute_synchrotron_frequency(E0, V_rf, h, alpha_c, phi_s)
    % COMPUTE_SYNCHROTRON_FREQUENCY - Calculate synchrotron frequency
    %
    % Input:
    %   E0     - Beam energy [eV]
    %   V_rf   - RF voltage [V]
    %   h      - Harmonic number
    %   alpha_c- Momentum compaction factor
    %   phi_s  - Synchronous phase [rad]
    %
    % Output:
    %   omega_s - Synchrotron frequency [rad/s]
    %
    % Formula:
    %   ω_s = sqrt(h*e*V_RF*cos(φ_s)*α_c / (2π*E0))
    
    e_charge = 1.602176634e-19;
    
    numerator = h * e_charge * V_rf * cos(phi_s) * alpha_c;
    denominator = 2*pi * E0;
    
    if numerator < 0
        warning('Synchrotron frequency is imaginary - unstable condition');
        omega_s = NaN;
    else
        omega_s = sqrt(numerator / denominator);
    end
end

function fig_handle = plot_bunch_distribution(z, lambda, varargin)
    % PLOT_BUNCH_DISTRIBUTION - Visualize bunch profile
    %
    % Input:
    %   z      - Longitudinal coordinate [m]
    %   lambda - Bunch distribution
    %   varargin - Optional name-value pairs
    %
    % Optional:
    %   'title'  - Plot title (default: 'Bunch Distribution')
    %   'units'  - 'ps' or 'm' (default: 'ps')
    %   'gaussian_fit' - Add Gaussian fit (default: true)
    %   'figure' - Figure number (default: new figure)
    
    p = inputParser;
    addParameter(p, 'title', 'Bunch Distribution', @ischar);
    addParameter(p, 'units', 'ps', @ischar);
    addParameter(p, 'gaussian_fit', true, @islogical);
    addParameter(p, 'figure', [], @isnumeric);
    
    parse(p, varargin{:});
    
    % Scale coordinates
    if strcmpi(p.Results.units, 'ps')
        z_plot = z * 1e12;
        xlabel_str = 'z [ps]';
    else
        z_plot = z;
        xlabel_str = 'z [m]';
    end
    
    % Create figure
    if isempty(p.Results.figure)
        fig_handle = figure;
    else
        fig_handle = figure(p.Results.figure);
    end
    
    % Normalize distribution
    lambda_norm = lambda / max(lambda);
    
    % Plot distribution
    plot(z_plot, lambda_norm, 'b-', 'LineWidth', 2.5);
    hold on;
    grid on;
    
    % Add Gaussian fit if requested
    if p.Results.gaussian_fit
        sigma = sqrt(sum((z - mean(z)).^2 .* lambda_norm) / sum(lambda_norm));
        z_gaussian = linspace(min(z), max(z), 200);
        lambda_gaussian = exp(-z_gaussian.^2 / (2*sigma^2));
        
        if strcmpi(p.Results.units, 'ps')
            plot(z_gaussian * 1e12, lambda_gaussian/max(lambda_gaussian), ...
                'r--', 'LineWidth', 1.5, 'DisplayName', sprintf('Gaussian (σ=%.2f ps)', sigma*1e12));
        else
            plot(z_gaussian, lambda_gaussian/max(lambda_gaussian), ...
                'r--', 'LineWidth', 1.5, 'DisplayName', sprintf('Gaussian (σ=%.2e m)', sigma));
        end
    end
    
    xlabel(xlabel_str);
    ylabel('Normalized intensity');
    title(p.Results.title);
    legend('Distribution', 'Gaussian fit');
    xlim([min(z_plot), max(z_plot)]);
    ylim([0, 1.1]);
end

function fig_handle = plot_stability_map(I_scan, detune_scan, stability_matrix, varargin)
    % PLOT_STABILITY_MAP - Create Robinson stability diagram
    %
    % Input:
    %   I_scan - Current scan array [A]
    %   detune_scan - Detuning scan array [Hz]
    %   stability_matrix - Boolean stability matrix
    %   varargin - Optional parameters
    
    p = inputParser;
    addParameter(p, 'title', 'Robinson Stability Map', @ischar);
    addParameter(p, 'cmap', 'RdYlGn', @ischar);
    
    parse(p, varargin{:});
    
    fig_handle = figure;
    
    % Create 2D color map
    imagesc(I_scan, detune_scan/1e3, stability_matrix);
    set(gca, 'YDir', 'normal');
    
    colormap(p.Results.cmap);
    colorbar;
    
    xlabel('Beam Current [A]');
    ylabel('Detuning [kHz]');
    title(p.Results.title);
end

function is_valid = validate_beam_parameters(beam, ring)
    % VALIDATE_BEAM_PARAMETERS - Check parameter validity
    %
    % Input:
    %   beam - BeamParameters object
    %   ring - RingParameters object
    %
    % Output:
    %   is_valid - Boolean, true if all parameters valid
    
    is_valid = true;
    
    % Check energy
    if beam.E0 <= 0
        warning('Beam energy must be positive');
        is_valid = false;
    end
    
    % Check current
    if beam.I0 <= 0
        warning('Beam current must be positive');
        is_valid = false;
    end
    
    % Check bunch parameters
    if beam.sigma_z0 <= 0
        warning('Bunch length must be positive');
        is_valid = false;
    end
    
    if beam.sigma_delta0 <= 0 || beam.sigma_delta0 > 0.1
        warning('Energy spread seems unrealistic');
        is_valid = false;
    end
    
    % Check ring parameters
    if ring.circumference <= 0
        warning('Ring circumference must be positive');
        is_valid = false;
    end
    
    if ring.alpha_c <= 0
        warning('Momentum compaction must be positive');
        is_valid = false;
    end
end

function wake = interpolate_wake_potential(z, wake_data)
    % INTERPOLATE_WAKE_POTENTIAL - Interpolate wake function
    %
    % Input:
    %   z         - Position array [m]
    %   wake_data - Structure with wake function data
    %
    % Output:
    %   wake - Interpolated wake potential [V]
    
    if nargin < 2 || isempty(wake_data)
        % Default: no wake
        wake = zeros(size(z));
        return;
    end
    
    % Linear interpolation
    z_wake = wake_data.z;
    V_wake = wake_data.V;
    
    wake = interp1(z_wake, V_wake, z, 'linear', 0);
end

function Z_matrix = compute_beam_loading_matrix(beam, cavities, ring)
    % COMPUTE_BEAM_LOADING_MATRIX - Compute cavity-beam coupling matrix
    %
    % Input:
    %   beam - BeamParameters object
    %   cavities - Cell array of RFCavity objects
    %   ring - RingParameters object
    %
    % Output:
    %   Z_matrix - Beam loading impedance matrix
    
    N_cavities = length(cavities);
    N_bunches = beam.N_bunches;
    
    % Initialize matrix
    Z_matrix = zeros(N_cavities, N_bunches);
    
    % Compute impedance for each cavity
    omega_rev = 2*pi / ring.T_rev;  % Revolution frequency
    
    for k = 1:N_cavities
        cavity = cavities{k};
        Z_cavity = cavity.compute_impedance(omega_rev);
        
        % Fill matrix
        Z_matrix(k, :) = abs(Z_cavity) * ones(1, N_bunches);
    end
end

function success = export_results_to_csv(filename, results, beam, ring)
    % EXPORT_RESULTS_TO_CSV - Save results to CSV file
    %
    % Input:
    %   filename - Output filename
    %   results - Results structure
    %   beam - BeamParameters object
    %   ring - RingParameters object
    %
    % Output:
    %   success - Boolean, true if export successful
    
    try
        fid = fopen(filename, 'w');
        
        % Header
        fprintf(fid, '%s\n', 'ALBuMS MATLAB Results Export');
        fprintf(fid, '%s\n', datestr(now));
        fprintf(fid, '\n');
        
        % Beam parameters
        fprintf(fid, 'Beam Parameters\n');
        fprintf(fid, 'Energy (GeV),%f\n', beam.E0/1e9);
        fprintf(fid, 'Current (mA),%f\n', beam.I0*1e3);
        fprintf(fid, 'Bunch length (ps),%f\n', beam.sigma_z0*1e12);
        fprintf(fid, '\n');
        
        % Ring parameters
        fprintf(fid, 'Ring Parameters\n');
        fprintf(fid, 'Circumference (m),%f\n', ring.circumference);
        fprintf(fid, 'Energy loss per turn (keV),%f\n', ring.U0/1e3);
        fprintf(fid, '\n');
        
        fclose(fid);
        success = true;
        
    catch
        warning('Failed to export to CSV');
        success = false;
    end
end

function [ring, beam, cavities] = load_machine_parameters(config_file)
    % LOAD_MACHINE_PARAMETERS - Load machine from configuration file
    %
    % Input:
    %   config_file - Path to configuration file (JSON or MAT format)
    %
    % Output:
    %   ring - RingParameters object
    %   beam - BeamParameters object
    %   cavities - Cell array of RFCavity objects
    
    if endswith(config_file, '.mat')
        load(config_file, 'ring', 'beam', 'cavities');
    elseif endswith(config_file, '.json')
        json_data = jsondecode(fileread(config_file));
        % Parse JSON structure
        ring = RingParameters('custom', ...
            'E0', json_data.ring.E0, ...
            'circumference', json_data.ring.circumference);
        beam = BeamParameters(ring.E0, json_data.beam.I0);
        % Parse cavities...
        cavities = {};
    else
        error('Unsupported config file format');
    end
end

%% ===== DISPLAY FUNCTION =====

function display_utility_functions()
    % DISPLAY_UTILITY_FUNCTIONS - List all available functions
    
    fprintf('\n');
    fprintf('ALBuMS Utility Functions Library\n');
    fprintf('================================\n\n');
    
    functions_list = {
        'compute_bunch_parameters', 'Calculate bunch statistics'
        'compute_momentum_compaction', 'Calculate α_c'
        'compute_synchrotron_frequency', 'Calculate ω_s'
        'plot_bunch_distribution', 'Visualize bunch profile'
        'plot_stability_map', 'Robinson stability diagram'
        'validate_beam_parameters', 'Parameter validation'
        'interpolate_wake_potential', 'Wake function interpolation'
        'compute_beam_loading_matrix', 'Beam loading coupling'
        'export_results_to_csv', 'Export to CSV'
        'load_machine_parameters', 'Load from config file'
    };
    
    for i = 1:size(functions_list, 1)
        fprintf('  %-30s - %s\n', functions_list{i,1}, functions_list{i,2});
    end
    
    fprintf('\n');
end
