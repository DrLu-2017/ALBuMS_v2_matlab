classdef RingParameters < handle
    % RingParameters - Class for storage ring parameters
    % Contains fundamental accelerator physics parameters needed for stability analysis
    %
    % References:
    % [1] Wiedemann, H. (2015). Particle Accelerator Physics (3rd ed.)
    % [2] CERN Accelerator School lectures on beam dynamics

    properties
        % Energy and losses
        E0          % Beam energy [eV]
        U0          % Energy loss per turn [J]

        % Lattice parameters
        circumference  % Ring circumference [m]
        alpha_c     % Momentum compaction factor

        % Radiation damping
        tau_s       % Synchrotron radiation damping time [s]
        tau_x       % Horizontal damping time [s]
        tau_y       % Vertical damping time [s]

        % Computed parameters
        T0          % Revolution period [s]
        f0          % Revolution frequency [Hz]
        omega_0     % Revolution angular frequency [rad/s]
        gamma       % Lorentz factor

        % Lattice parameters (optional)
        bending_radius  % Bending radius [m]
        damping_partition_js  % Partition number (usually 2 for dipole)
    end

    properties(Constant)
        c_light = 299792458;  % Speed of light [m/s]
        e_charge = 1.602176634e-19;  % Elementary charge [C]
        r_e = 2.8179403262e-15;  % Classical electron radius [m]
    end

    methods
        function obj = RingParameters(varargin)
            % Constructor - flexible parameter specification
            % Usage examples:
            %   ring = RingParameters('E0', 2.75e9, 'circumference', 354.1, ...);
            %   ring = RingParameters('SOLEIL_II');  % Predefined machine

            % Parse input - can be either name-value pairs or machine preset
            if nargin == 1 && ischar(varargin{1})
                % Predefined machine
                machine_name = varargin{1};
                obj.init_from_preset(machine_name);
            else
                % Name-value pair input
                p = inputParser;
                addParameter(p, 'E0', 2.75e9, @isnumeric);
                addParameter(p, 'circumference', 354.1, @isnumeric);
                addParameter(p, 'alpha_c', 9.4e-5, @isnumeric);
                addParameter(p, 'U0', [], @(x) isempty(x) || isnumeric(x));
                addParameter(p, 'tau_s', [], @(x) isempty(x) || isnumeric(x));
                addParameter(p, 'damping_partition_js', 2, @isnumeric);
                parse(p, varargin{:});

                obj.E0 = p.Results.E0;
                obj.circumference = p.Results.circumference;
                obj.alpha_c = p.Results.alpha_c;
                obj.damping_partition_js = p.Results.damping_partition_js;

                % Compute basic parameters
                obj.compute_basic_parameters();

                % Energy loss (if not provided, compute from synchrotron radiation)
                if isempty(p.Results.U0)
                    obj.compute_energy_loss();
                else
                    obj.U0 = p.Results.U0;
                end

                % Damping time (if not provided, compute)
                if isempty(p.Results.tau_s)
                    obj.compute_damping_times();
                else
                    obj.tau_s = p.Results.tau_s;
                end
            end
        end

        function init_from_preset(obj, machine_name)
            % Initialize from predefined machine parameters

            switch lower(machine_name)
                case 'soleil'
                    % Original SOLEIL
                    obj.E0 = 2.75e9;  % GeV
                    obj.circumference = 354.1;  % m
                    obj.alpha_c = 9.4e-5;
                    obj.damping_partition_js = 2;
                    obj.compute_basic_parameters();
                    obj.U0 = 57e3 * obj.e_charge;  % J
                    obj.tau_s = 11.9e-3;  % s

                case 'soleil_ii'
                    % SOLEIL II Upgrade
                    obj.E0 = 2.75e9;  % GeV (same energy)
                    obj.circumference = 354.1;  % m (same circumference)
                    obj.alpha_c = 9.4e-5;  % momentum compaction
                    obj.damping_partition_js = 2;
                    obj.compute_basic_parameters();
                    obj.U0 = 682e3 * obj.e_charge;  % J (higher due to more bend magnets)
                    obj.tau_s = 11.9e-3;  % s

                case 'esrf_ebs'
                    % ESRF EBS (Extremely Brilliant Source)
                    obj.E0 = 6e9;  % 6 GeV
                    obj.circumference = 844;  % m
                    obj.alpha_c = 2.7e-4;
                    obj.damping_partition_js = 2.0;
                    obj.compute_basic_parameters();
                    obj.U0 = 228e3 * obj.e_charge;  % J
                    obj.tau_s = 7.2e-3;  % s

                case 'petra_iii'
                    % PETRA III at DESY
                    obj.E0 = 6e9;  % 6 GeV
                    obj.circumference = 2304;  % m
                    obj.alpha_c = 1.28e-4;
                    obj.damping_partition_js = 2;
                    obj.compute_basic_parameters();
                    obj.U0 = 58.7e3 * obj.e_charge;  % J
                    obj.tau_s = 25e-3;  % s

                case 'aps_ii'
                    % APS-II (Advanced Photon Source II)
                    obj.E0 = 6e9;  % 6 GeV
                    obj.circumference = 1104;  % m
                    obj.alpha_c = 1.1e-5;
                    obj.damping_partition_js = 2;
                    obj.compute_basic_parameters();
                    obj.U0 = 87e3 * obj.e_charge;  % J
                    obj.tau_s = 8.5e-3;  % s

                otherwise
                    error('Unknown machine: %s', machine_name);
            end
        end

        function compute_basic_parameters(obj)
            % Compute fundamental revolution parameters

            obj.T0 = obj.circumference / obj.c_light;
            obj.f0 = 1 / obj.T0;
            obj.omega_0 = 2*pi * obj.f0;
            obj.gamma = obj.E0 / (0.511e6);  % Electron rest energy: 0.511 MeV
        end

        function compute_energy_loss(obj)
            % Compute energy loss per turn from synchrotron radiation
            % Formula: U0 = C_gamma * (E0)^4 / (2*pi*(rho)^3)
            % where C_gamma = 8.85 × 10^-5 m/(GeV^3)

            C_gamma = 8.85e-5;  % [m/GeV^3]
            rho = obj.circumference / (2*pi);  % Average bending radius

            E_GeV = obj.E0 / 1e9;
            U0_keV = C_gamma * E_GeV^4 / (2*pi * rho^3) * 1e3;  % Convert to keV
            obj.U0 = U0_keV * 1e3 * obj.e_charge;  % Convert to Joules
        end

        function compute_damping_times(obj)
            % Compute synchrotron radiation damping times
            % Formula: tau = 4*pi*gamma / (3*r_e*c*C_gamma*(E0)^3/rho^3)

            C_gamma = 8.85e-5;  % [m/GeV^3]
            rho = obj.circumference / (2*pi);
            E_GeV = obj.E0 / 1e9;

            % Energy damping time (synchrotron)
            obj.tau_s = 4*pi * obj.gamma / (3 * obj.r_e * obj.c_light * ...
                C_gamma * E_GeV^3 / rho^3);

            % Betatron damping times (often equal for dipole-only bending)
            obj.tau_x = obj.tau_s / obj.damping_partition_js;
            obj.tau_y = obj.tau_s / obj.damping_partition_js;
        end

        function display_parameters(obj)
            % Display ring parameters in formatted way

            fprintf('\n===== RING PARAMETERS =====\n');
            fprintf('Machine: %.2f GeV, Circumference: %.1f m\n', obj.E0/1e9, obj.circumference);
            fprintf('Revolution frequency: %.3f MHz\n', obj.f0/1e6);
            fprintf('Momentum compaction: %.2e\n', obj.alpha_c);
            fprintf('Energy loss/turn: %.2f keV\n', obj.U0/obj.e_charge/1e3);
            fprintf('Synchrotron damping time: %.2f ms\n', obj.tau_s*1e3);
            fprintf('Lorentz factor gamma: %.0f\n', obj.gamma);
            fprintf('============================\n\n');
        end

        function [Q, tune] = betatron_tune_from_phase(obj, phase_advance)
            % Convert phase advance (in radians) to betatron tune
            % tune = phase_advance / (2*pi)

            tune = phase_advance / (2*pi);
            Q = mod(tune, 1);  % Fractional part
        end

        function transition_energy = compute_transition_energy(obj)
            % Compute transition energy where alpha_c = 0
            % E_transition = m_e * c^2 / sqrt(alpha_c)

            transition_energy = 0.511e6 * 1 / sqrt(obj.alpha_c);  % eV
        end
    end
end
