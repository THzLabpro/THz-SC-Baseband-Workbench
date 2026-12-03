function varargout = SC_Workbench(command, varargin)
%SC_WORKBENCH Student entry point for uncoded simulation and 47DR files.

root = fileparts(mfilename('fullpath'));
addpath(fullfile(root, 'code'));
addpath(fullfile(root, 'code', 'plotting'));
addpath(fullfile(root, 'code', 'result_management'));
if nargin < 1 || isempty(command)
    print_usage();
    if ~usejava('desktop')
        return;
    end
    choice = strtrim(input('选择 simulate、export47dr、import47dr 或 history: ', 's'));
    if isempty(choice), return; end
    command = choice;
end
command = lower(char(string(command)));
switch command
    case {'simulate','offline'}
        profile = argument(varargin, 1, 'sc_sim_qpsk');
        seed = argument(varargin, 2, []);
        results_root = argument(varargin, 3, '');
        result = run_offline_simulation(root, profile, seed, results_root);
    case {'export47dr','export'}
        profile = argument(varargin, 1, '47dr_qpsk_loopback');
        seed = argument(varargin, 2, []);
        results_root = argument(varargin, 3, '');
        result = export_47dr(root, profile, seed, results_root);
    case {'import47dr','import'}
        if numel(varargin) < 2
            if ~usejava('desktop')
                error('SC_Workbench:ImportInputs', ...
                    'Use SC_Workbench(''import47dr'', capture_path, reference_path, payload_pair).');
            end
            capture_path = input('输入回采 CSV 或 MAT 路径: ', 's');
            reference_path = input('输入匹配的 reference.mat 路径: ', 's');
            pair = input('输入 payload_pair，默认 A: ', 's');
            if isempty(pair), pair = 'A'; end
            import_options = struct();
        else
            capture_path = varargin{1};
            reference_path = varargin{2};
            pair = argument(varargin, 3, 'A');
            import_options = argument(varargin, 4, struct());
            if ischar(import_options) || (isstring(import_options) && isscalar(import_options))
                import_options = struct('output_dir', char(import_options));
            end
        end
        result = msiq.import_47dr_capture( ...
            capture_path, reference_path, pair, import_options);
    case {'history','results'}
        result = show_history(root);
    case {'help','?'}
        print_usage();
        result = [];
    otherwise
        error('SC_Workbench:Command', ...
            'Unknown command. Use simulate, export47dr, import47dr, history, or help.');
end
if nargout > 0, varargout{1} = result; end
end

function result = run_offline_simulation(root, profile, seed, results_root)
if isempty(results_root), results_root = fullfile(root, 'results'); end
cfg = msiq.build_config(profile);
if isempty(seed), seed = cfg.experiment.seed_values(1); end
settings = struct('ProjectRoot', root, ...
    'ResultsRoot', results_root, ...
    'OutputCategory', 'simulation', 'RunType', 'simulation', ...
    'ExecutionMode', 'simulation', 'NameParts', {{profile}}, ...
    'ProjectName', 'THz-SC-Baseband-Workbench', ...
    'TestName', 'Single-carrier offline simulation', ...
    'EntryPoint', 'SC_Workbench simulate', ...
    'RunPurpose', 'validation', ...
    'Parameters', struct('modulation_order', cfg.waveform.modulation_order, ...
        'fec_enabled', logical(cfg.fec.enabled)));
run = Result_Create_Run(settings);
try
    [waveforms, ref] = msiq.generate_waveforms(cfg, seed);
    raw = msiq.simulate_capture(waveforms, cfg, 'A', cfg.simulation);
    decoded = msiq.decode_capture(raw, ref, cfg);
    condition = struct('condition_id', sprintf('%s offline', profile));
    plot = msiq.plotting.demod_dashboard( ...
        fullfile(run.OutputDir, 'overview.png'), raw, decoded, cfg, condition, false);
    save(fullfile(run.DataDir, 'simulation.mat'), ...
        'waveforms', 'raw', 'decoded', 'cfg', '-v7');
    write_metric_csv(fullfile(run.OutputDir, 'summary.csv'), decoded, cfg);
    status = 'completed';
    if ~decoded.pass, status = 'completed_with_failures'; end
    Result_Finalize_Run(run, status);
    result = struct('status', status, 'output_dir', run.OutputDir, ...
        'decoded', decoded, 'plot', plot);
catch exception
    Result_Finalize_Run(run, 'failed', 'processing_failed', [], exception.message);
    rethrow(exception);
end
end

function result = export_47dr(root, profile, seed, results_root)
if isempty(results_root), results_root = fullfile(root, 'results'); end
settings = struct('ProjectRoot', root, ...
    'ResultsRoot', results_root, ...
    'OutputCategory', 'analysis', 'RunType', 'analysis', ...
    'ExecutionMode', 'offline_analysis', ...
    'NameParts', {{'47DR','TX',profile}}, ...
    'ProjectName', 'THz-SC-Baseband-Workbench', ...
    'TestName', '47DR waveform export', ...
    'EntryPoint', 'SC_Workbench export47dr', ...
    'RunPurpose', 'validation');
run = Result_Create_Run(settings);
try
    folder = fullfile(run.OutputDir, 'waveform');
    exported = msiq.export_47dr_waveform(profile, folder, seed);
    Result_Finalize_Run(run, 'completed');
    result = exported;
    result.run_dir = run.OutputDir;
catch exception
    Result_Finalize_Run(run, 'failed', 'processing_failed', [], exception.message);
    rethrow(exception);
end
end

function result = show_history(root)
results_root = fullfile(root, 'results');
result = struct('results_root', results_root, 'runs', {{} });
if ~isfolder(results_root)
    fprintf('还没有历史结果。运行 simulate 或 import47dr 后，这里会列出结果。\n');
    return;
end
categories = {'simulation','analysis'};
runs = {};
for category_index = 1:numel(categories)
    category_root = fullfile(results_root, categories{category_index});
    listing = dir(category_root);
    listing = listing([listing.isdir] & ~ismember({listing.name}, {'.','..'}));
    for index = 1:numel(listing)
        runs{end+1} = fullfile(category_root, listing(index).name); %#ok<AGROW>
    end
end
runs = sort(runs, 'descend');
if isempty(runs)
    fprintf('还没有历史结果。\n');
else
    fprintf('历史结果目录\n');
    for index = 1:numel(runs)
        fprintf('  %s\n', runs{index});
    end
end
result.runs = runs;
end

function write_metric_csv(path, decoded, cfg)
stream = decoded.primary_streams(1);
fid = Result_Open_File_Retry(path, 'w');
if fid < 0, error('SC_Workbench:SummaryWrite', 'Could not create the summary CSV.'); end
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, 'status,modulation_order,fec_enabled,pre_fec_ber,pre_fec_errors,pre_fec_bits,evm_rms,mer_db\n');
fprintf(fid, '%s,%d,%d,%.15g,%d,%d,%.15g,%.15g\n', ...
    stream.fec.status, cfg.waveform.modulation_order, stream.fec.enabled, ...
    stream.pre_fec_ber, stream.pre_fec_bit_error_count, ...
    stream.pre_fec_bit_count, stream.evm_rms, stream.mer_db);
end

function value = argument(values, index, fallback)
if numel(values) >= index && ~isempty(values{index})
    value = values{index};
else
    value = fallback;
end
end

function print_usage()
fprintf(['SC_Workbench commands\n', ...
    '  SC_Workbench(''simulate'', ''sc_sim_qpsk'')\n', ...
    '  SC_Workbench(''export47dr'', ''47dr_qpsk_loopback'')\n', ...
    '  SC_Workbench(''import47dr'', capture_path, reference_path, ''A'')\n', ...
    '  SC_Workbench(''history'')\n']);
end
