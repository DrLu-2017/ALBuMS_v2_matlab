% startup.m - ALBuMS MATLAB Initialization Script
% Run this script once to set up all paths and initialize the package

clear; clc;

fprintf('\n');
fprintf('╔═══════════════════════════════════════════════════════════╗\n');
fprintf('║                                                           ║\n');
fprintf('║        ALBuMS MATLAB - Initialization Script              ║\n');
fprintf('║     Algorithms for Longitudinal Multibunch Stability      ║\n');
fprintf('║                                                           ║\n');
fprintf('╚═══════════════════════════════════════════════════════════╝\n\n');

% Get current directory
current_dir = pwd;
script_dir = fileparts(mfilename('fullpath'));

% Add all paths
fprintf('[1/5] Adding source paths...\n');
addpath(genpath(fullfile(script_dir, 'src')));
addpath(genpath(fullfile(script_dir, 'examples')));
addpath(genpath(fullfile(script_dir, 'tests')));
fprintf('      ✓ Paths added\n');

% Save paths for future sessions
fprintf('[2/5] Saving paths...\n');
savepath;
fprintf('      ✓ Paths saved (persistent)\n');

% Run quick verification
fprintf('[3/5] Verifying installation...\n');
try
    % Test core classes exist
    ring_test = RingParameters('SOLEIL_II');
    beam_test = BeamParameters(ring_test.E0, 0.5);
    cavity_test = RFCavity('main', 'active');
    fprintf('      ✓ Core classes: OK\n');

    % Test functions
    [lambda, phi_s, z, conv] = haissinski_solver_enhanced(...
        beam_test, ring_test, cavity_test, [], ...
        struct('max_iter', 5, 'verbose', false));
    fprintf('      ✓ Haïssinski solver: OK\n');

    fprintf('      ✓ All systems ready!\n');
catch ME
    fprintf('      ✗ ERROR: %s\n', ME.message);
    fprintf('         Please check installation.\n');
end

% Display system info
fprintf('[4/5] System Information\n');
fprintf('      MATLAB Version: %s\n', version('-release'));
fprintf('      Platform: %s\n', computer);
fprintf('      Installation Path: %s\n', script_dir);

% Quick start menu
fprintf('[5/5] Quick Start Options\n');
fprintf('\n');
fprintf('Type any of these commands to get started:\n\n');
fprintf('  example_comprehensive_SOLEIL_II  - Run full analysis example\n');
fprintf('  run_all_tests                     - Run test suite\n');
fprintf('  help BeamParameters               - Class documentation\n');
fprintf('  help RFCavity                     - Class documentation\n');
fprintf('  help RingParameters               - Class documentation\n');
fprintf('  help haissinski_solver_enhanced   - Function documentation\n\n');

fprintf('║ Installation complete! Ready to use ALBuMS.\n\n');
