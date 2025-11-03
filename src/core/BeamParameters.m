classdef BeamParameters < handle
    % BeamParameters - Class for storing beam and machine parameters
    % Based on ALBuMS Python package structure
    %
    % References:
    % [1] Gamelin et al., Phys. Rev. Accel. Beams 28, 054401 (2025)
    % [2] He et al., Phys. Rev. Accel. Beams 26, 064403 (2023)

    properties
        % Beam energy and current
        E0          % Beam energy [eV]
        I0          % Total beam current [A]

        % Bunch parameters
        sigma_z0    % Natural bunch length (RMS) [m]
        sigma_delta0 % Natural energy spread (RMS) [relative]
        N_bunches   % Number of bunches
        fill_pattern % Logical array indicating filled/empty buckets

        % Derived parameters
        omega_s0    % Synchrotron angular frequency [rad/s]
        f_s0        % Synchrotron frequency [Hz]
        T_s0        % Synchrotron period [s]
    end

    methods
        function obj = BeamParameters(E0, I0, varargin)
            % Constructor
            % Usage: beam = BeamParameters(E0, I0, 'N_bunches', 416)

            obj.E0 = E0;
            obj.I0 = I0;

            % Parse optional parameters
            p = inputParser;
            addParameter(p, 'sigma_z0', 3e-3, @isnumeric);
            addParameter(p, 'sigma_delta0', 1e-3, @isnumeric);
            addParameter(p, 'N_bunches', 416, @isnumeric);
            addParameter(p, 'fill_pattern', [], @(x) islogical(x) || isnumeric(x));
            parse(p, varargin{:});

            obj.sigma_z0 = p.Results.sigma_z0;
            obj.sigma_delta0 = p.Results.sigma_delta0;
            obj.N_bunches = p.Results.N_bunches;

            % Default fill pattern: uniform filling
            if isempty(p.Results.fill_pattern)
                obj.fill_pattern = true(1, p.Results.N_bunches);
            else
                obj.fill_pattern = logical(p.Results.fill_pattern);
            end
        end

        function update_synchrotron_frequency(obj, ring, main_cavity)
            % Compute synchrotron frequency from ring and cavity parameters
            % omega_s = sqrt(h * alpha_c * e * V_rf * cos(phi_s) / (2*pi*E0))

            e = 1.602176634e-19;  % Elementary charge [C]

            omega_0 = 2*pi / ring.T0;  % Revolution angular frequency

            obj.omega_s0 = sqrt(main_cavity.h * ring.alpha_c * e * ...
                main_cavity.V_rf * cos(main_cavity.phi_s) * omega_0^2 / obj.E0);

            obj.f_s0 = obj.omega_s0 / (2*pi);
            obj.T_s0 = 1 / obj.f_s0;
        end

        function bunch_current = get_bunch_current(obj)
            % Compute current per bunch for filled bunches
            N_filled = sum(obj.fill_pattern);
            bunch_current = obj.I0 / N_filled;
        end
    end
end
