function [state_history, bunch_monitor] = longitudinal_tracking_simulation(...
    beam, ring, cavities, n_turns, initial_state, options)
% LONGITUDINAL_TRACKING_SIMULATION - Macroparticle tracking in phase space
%
% Simulates longitudinal bunch dynamics turn-by-turn including:
%   - RF acceleration from cavities
%   - Synchrotron radiation damping
%   - Quantum excitation
%   - Space charge effects (optional)
%
% INPUTS:
%   beam: BeamParameters object
%   ring: RingParameters object
%   cavities: Array of RFCavity objects
%   n_turns: Number of turns to simulate
%   initial_state: Initial particle state [z, delta] (N_particles x 2)
%   options: Simulation options (struct)
%       .N_particles: Number of macroparticles (default: 1000)
%       .verbose: Print progress (default: true)
%       .monitor_every: Monitor interval (default: 10)
%       .include_sr_damping: Include SR damping (default: true)
%       .include_quantum: Include quantum excitation (default: true)
%
% OUTPUTS:
%   state_history: Cell array of particle states over time
%   bunch_monitor: Structure with bunch parameters vs turn
%
% REFERENCES:
% [1] Aiba, M. et al. IPAC2012
% [2] Tesch, N. et al. IPAC2018

    %% Parse options
    if nargin < 6 || isempty(options)
        options = struct();
    end

    defaults = struct(...
        'N_particles', 1000, ...
        'verbose', true, ...
        'monitor_every', 10, ...
        'include_sr_damping', true, ...
        'include_quantum', true, ...
        'use_gpu', false);

    options = merge_structures(defaults, options);

    %% Initialize
    c = 299792458;
    e = 1.602176634e-19;

    if nargin < 5 || isempty(initial_state)
        % Generate initial state: Gaussian distribution in phase space
        sigma_z = beam.sigma_z0;
        sigma_delta = beam.sigma_delta0;

        z_initial = sigma_z * randn(options.N_particles, 1);
        delta_initial = sigma_delta * randn(options.N_particles, 1);
        initial_state = [z_initial, delta_initial];
    end

    N_particles = size(initial_state, 1);
    state = initial_state;

    %% Pre-allocate storage
    state_history = cell(1, ceil(n_turns / options.monitor_every) + 1);
    state_history{1} = state;

    %% Monitor setup
    bunch_monitor.turns = [];
    bunch_monitor.sigma_z = [];
    bunch_monitor.sigma_delta = [];
    bunch_monitor.bunch_length = [];
    bunch_monitor.energy_spread = [];

    if options.verbose
        fprintf('\n===== TRACKING SIMULATION =====\n');
        fprintf('N_particles: %d\n', N_particles);
        fprintf('N_turns: %d\n', n_turns);
        fprintf('Monitoring every %d turns\n', options.monitor_every);
    end

    %% Main tracking loop
    for turn = 1:n_turns

        % RF acceleration
        z_particles = state(:, 1);
        delta_particles = state(:, 2);

        % Voltage at each particle's position
        V_rf_vec = zeros(N_particles, 1);
        for c_idx = 1:length(cavities)
            cavity = cavities(c_idx);
            phase = 2*pi * cavity.m * cavity.f_rf / c * z_particles;
            V_rf_vec = V_rf_vec + cavity.V_rf * sin(phase + cavity.phi_s);
        end

        % Energy change
        d_delta = V_rf_vec / beam.E0 - ring.U0 / beam.E0;  % Energy change per turn

        % Synchrotron radiation damping
        if options.include_sr_damping
            damping_factor = exp(-1 / ring.tau_s / (ring.T0 * options.monitor_every));
            delta_particles = delta_particles * damping_factor;
        end

        % Add energy change
        delta_particles = delta_particles + d_delta;

        % Quantum excitation
        if options.include_quantum
            quantum_noise = (ring.U0 / beam.E0) * 0.01 * randn(N_particles, 1);  % ~1% relative noise
            delta_particles = delta_particles + quantum_noise;
        end

        % Longitudinal position change (synchrotron motion)
        alpha = ring.alpha_c;
        z_particles = z_particles + alpha * ring.T0 * c * delta_particles;

        % Update state
        state = [z_particles, delta_particles];

        % Monitor and store
        if mod(turn, options.monitor_every) == 0
            monitor_idx = turn / options.monitor_every + 1;
            state_history{monitor_idx} = state;

            bunch_monitor.turns = [bunch_monitor.turns, turn];
            bunch_monitor.sigma_z = [bunch_monitor.sigma_z, std(z_particles)];
            bunch_monitor.sigma_delta = [bunch_monitor.sigma_delta, std(delta_particles)];
            bunch_monitor.bunch_length = [bunch_monitor.bunch_length, 4*std(z_particles)];
            bunch_monitor.energy_spread = [bunch_monitor.energy_spread, std(delta_particles)/beam.sigma_delta0];

            if options.verbose && mod(turn, 100) == 0
                fprintf('Turn %5d: σ_z = %.3f ps, σ_δ = %.2e\n', ...
                    turn, std(z_particles)*1e12, std(delta_particles));
            end
        end
    end

    if options.verbose
        fprintf('\n✓ Simulation complete!\n\n');
    end
end

function [growth_rate, threshold, perturbation_history] = analyze_mode_growth(...
    state_history, bunch_monitor, mode_number, options)
% ANALYZE_MODE_GROWTH - Analyze growth of specific mode during tracking
%
% Computes mode amplitude and growth rate from tracking history
%
% INPUTS:
%   state_history: Cell array of particle states from tracking
%   bunch_monitor: Monitoring structure from tracking
%   mode_number: Which mode to analyze (0=dipole, 1=quadrupole, etc.)
%   options: Analysis options
%
% OUTPUTS:
%   growth_rate: Exponential growth rate [1/turn]
%   threshold: Threshold current if mode becomes unstable
%   perturbation_history: Mode amplitude vs turn

    fprintf('\nAnalyzing mode %d growth...\n', mode_number);

    perturbation_history = struct();
    perturbation_history.amplitude = [];
    perturbation_history.turns = [];

    % Extract mode amplitude from each state
    for k = 1:length(state_history)
        if ~isempty(state_history{k})
            state = state_history{k};
            z = state(:, 1);
            delta = state(:, 2);

            % Decompose into modes
            phase_vec = 2*pi * mode_number * (0:length(z)-1)' / length(z);
            mode_real = mean(delta .* cos(phase_vec));
            mode_imag = mean(delta .* sin(phase_vec));
            amplitude = sqrt(mode_real^2 + mode_imag^2);

            perturbation_history.amplitude = [perturbation_history.amplitude, amplitude];
            perturbation_history.turns = [perturbation_history.turns, (k-1)*10];  % Assuming 10 turn monitoring
        end
    end

    % Fit exponential to find growth rate
    if length(perturbation_history.amplitude) > 10
        amp = perturbation_history.amplitude(end-20:end);
        log_amp = log(amp + 1e-10);
        n = length(log_amp);
        p = polyfit(1:n, log_amp, 1);
        growth_rate = p(1);

        threshold = NaN;  % Would need stability scan to find
    else
        growth_rate = 0;
        threshold = NaN;
    end

    fprintf('Mode %d growth rate: %.3f /turn\n', mode_number, growth_rate);
end

function merge_tracked_and_equilibrium(lambda_eq, state_tracked, z_grid)
% Compare tracked distribution with Haïssinski equilibrium
% Shows how far tracking has drifted from equilibrium

    % Bin tracked particles
    [hist_tracked, bin_centers] = histcounts(state_tracked(:,1), z_grid);

    % Normalize
    hist_tracked = hist_tracked / sum(hist_tracked) * sum(lambda_eq);

    % Plot comparison
    figure;
    plot(z_grid*1e12, lambda_eq, 'b-', 'LineWidth', 2); hold on;
    plot(bin_centers*1e12, hist_tracked, 'r.', 'MarkerSize', 8);
    xlabel('z [ps]');
    ylabel('λ(z) [A/m]');
    title('Tracked Distribution vs Haïssinski Equilibrium');
    legend('Theory', 'Tracked');
    grid on;
end
