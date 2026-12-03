function cfg = build_config(profile)
%BUILD_CONFIG Load a public single-carrier profile without instrument settings.

if nargin < 1 || isempty(profile)
    profile = 'sc_sim_qpsk';
end
root = msiq.project_root();
default_path = fullfile(root, 'config', 'sc_sim_qpsk.json');
default_cfg = jsondecode(fileread(default_path));

if isstruct(profile)
    cfg = merge_recursive(default_cfg, profile);
    profile_path = '';
else
    profile_name = char(string(profile));
    if any(strcmpi(profile_name, {'default', 'v2'}))
        profile_name = 'sc_sim_qpsk';
    end
    if isfile(profile_name)
        profile_path = profile_name;
    else
        profile_path = fullfile(root, 'config', [profile_name, '.json']);
    end
    if ~isfile(profile_path)
        error('msiq:config:ProfileNotFound', ...
            'Configuration profile not found: %s', profile_path);
    end
    cfg = merge_recursive(default_cfg, jsondecode(fileread(profile_path)));
end

cfg.project_root = root;
cfg.profile_path = profile_path;
cfg.code_root = fullfile(root, 'code');
if ~(ischar(cfg.waveform.architecture) || ...
        (isstring(cfg.waveform.architecture) && isscalar(cfg.waveform.architecture))) || ...
        ~strcmpi(cfg.waveform.architecture, 'single_complex_stream')
    error('msiq:config:Architecture', ...
        'The public workbench supports single_complex_stream only.');
end
cfg.waveform.symbol_rate_hz = ...
    cfg.waveform.master_sample_rate_hz / cfg.waveform.selected_up;
cfg.waveform.master_samples_per_symbol = cfg.waveform.selected_up;
cfg.waveform.shaping_samples_per_symbol = cfg.waveform.selected_up;
cfg.waveform.awg_samples_per_symbol = ...
    cfg.waveform.awg_sample_rate_hz / cfg.waveform.symbol_rate_hz;
cfg.waveform.bits_per_symbol = log2(cfg.waveform.modulation_order);
cfg.waveform.decimation = ...
    cfg.waveform.master_sample_rate_hz / cfg.waveform.awg_sample_rate_hz;
if ~isfield(cfg.waveform, 'rate_generation_mode') || ...
        isempty(cfg.waveform.rate_generation_mode)
    cfg.waveform.rate_generation_mode = 'fixed_rate_rational_resample';
end
if ~isfield(cfg.fec, 'enabled')
    cfg.fec.enabled = false;
end
if ~isfield(cfg.receiver, 'reference_payload_policy')
    cfg.receiver.reference_payload_policy = 'metrics_only';
end
cfg.receiver.reference_payload_aided = false;
cfg.results_root = resolve_path(root, cfg.results.root);
validate_config(cfg);
end

function validate_config(cfg)
required_waveform = {'modulation_order','master_sample_rate_hz', ...
    'awg_sample_rate_hz','selected_up','up_candidates','rolloff', ...
    'rrc_span_symbols','if_center_hz','sync_length_symbols', ...
    'sync_repeats','training_symbols','pilot_interval_symbols', ...
    'guard_symbols','frame_repetitions','peak_scale'};
for index = 1:numel(required_waveform)
    if ~isfield(cfg.waveform, required_waveform{index})
        error('msiq:config:MissingField', ...
            'Waveform configuration is missing %s.', required_waveform{index});
    end
end
validateattributes(cfg.waveform.modulation_order, {'numeric'}, ...
    {'scalar','integer','finite'});
if ~ismember(cfg.waveform.modulation_order, [4 16])
    error('msiq:config:ModulationOrder', ...
        'Supported modulation orders are QPSK (4) and 16QAM (16).');
end
validateattributes(cfg.waveform.master_sample_rate_hz, {'numeric'}, ...
    {'scalar','positive','finite'});
validateattributes(cfg.waveform.awg_sample_rate_hz, {'numeric'}, ...
    {'scalar','positive','finite'});
validateattributes(cfg.waveform.selected_up, {'numeric'}, ...
    {'scalar','integer','positive','finite'});
if ~ismember(cfg.waveform.selected_up, cfg.waveform.up_candidates)
    error('msiq:config:BadUpsampling', ...
        'selected_up must be one of up_candidates.');
end
validateattributes(cfg.receiver.single_samples_per_symbol, {'numeric'}, ...
    {'scalar','integer','finite'});
if cfg.receiver.single_samples_per_symbol ~= 2
    error('msiq:config:ReceiverSps', ...
        'The feed-forward receiver timing stage requires 2 samples/symbol.');
end
validateattributes(cfg.fec.enabled, {'numeric','logical'}, ...
    {'scalar','binary'});
validateattributes(cfg.waveform.frame_repetitions, {'numeric'}, ...
    {'scalar','integer','positive','finite'});
if ~isfield(cfg.experiment, 'seed_values') || isempty(cfg.experiment.seed_values)
    error('msiq:config:MissingSeed', ...
        'experiment.seed_values must contain at least one seed.');
end
if logical(cfg.fec.enabled)
    msiq.fec.specification(cfg);
end
end

function path = resolve_path(root, value)
path = char(string(value));
if isempty(path)
    return;
end
if isempty(regexp(path, '^[A-Za-z]:[\\/]|^\\\\', 'once'))
    path = fullfile(root, path);
end
end

function out = merge_recursive(base, extra)
out = base;
if ~isstruct(extra) || ~isscalar(extra)
    error('msiq:config:InvalidProfile', 'A profile must decode to one struct.');
end
names = fieldnames(extra);
for index = 1:numel(names)
    name = names{index};
    if isfield(out, name) && isstruct(out.(name)) && ...
            isscalar(out.(name)) && isstruct(extra.(name)) && ...
            isscalar(extra.(name))
        out.(name) = merge_recursive(out.(name), extra.(name));
    else
        out.(name) = extra.(name);
    end
end
end
