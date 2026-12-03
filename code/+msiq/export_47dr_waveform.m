function out = export_47dr_waveform(profile, output_dir, seed, capacity_limit_samples)
%EXPORT_47DR_WAVEFORM Export a single I/Q pair for the current AWG importer.

if nargin < 1 || isempty(profile), profile = '47dr_qpsk_loopback'; end
root = msiq.project_root();
addpath(fullfile(root, 'code'));
addpath(fullfile(root, 'code', 'plotting'));
addpath(fullfile(root, 'code', 'result_management'));
if nargin < 2 || isempty(output_dir)
    run_name = [char(datetime('now', 'Format', 'yyyyMMdd_HHmmss')), '_47DR_TX'];
    output_dir = fullfile(root, 'results', 'analysis', run_name, 'waveform');
end
if nargin < 3, seed = []; end
if nargin < 4 || isempty(capacity_limit_samples)
    capacity_limit_samples = 524288;
end
cfg = msiq.build_config(profile);
if cfg.waveform.awg_sample_rate_hz ~= 9.8e9
    error('msiq:io47dr:SampleRate', ...
        'The compatible waveform format requires a 9.8 GSa/s AWG rate.');
end
cfg.waveform.frame_repetitions = 1;
cfg.waveform.awg_alignment_samples = 32;
if isempty(seed), seed = cfg.experiment.seed_values(1); end
validateattributes(capacity_limit_samples, {'numeric'}, ...
    {'scalar','integer','>=',32,'finite'});
[waveforms, ref] = msiq.generate_waveforms(cfg, seed);
frame_samples = double(ref.frame.symbol_count) * ...
    cfg.waveform.awg_sample_rate_hz / cfg.waveform.symbol_rate_hz;
sample_count = ceil(frame_samples/32)*32;
if sample_count < 32 || sample_count > capacity_limit_samples
    error('msiq:io47dr:Capacity', ...
        'Aligned waveform length %d exceeds the configured capacity of %d samples.', ...
        sample_count, capacity_limit_samples);
end
waveform = double(waveforms.awg_dac_data(:,1:2));
if size(waveform,1) > sample_count
    excess = waveform(sample_count+1:end,:);
    if any(abs(excess(:)) > 1e-10)
        error('msiq:io47dr:FrameLength', ...
            'Generated samples exceed the aligned frame length by nonzero data.');
    end
    waveform = waveform(1:sample_count,:);
elseif size(waveform,1) < sample_count
    waveform(end+1:sample_count,:) = 0;
end
if any(~isfinite(waveform(:))) || max(abs(waveform(:))) > 1+1e-12
    error('msiq:io47dr:WaveformRange', ...
        'I/Q samples must be finite and within full scale.');
end
waveform_i16 = int16(4*round(max(min(waveform,1),-1)*8191));
if any(mod(double(waveform_i16(:)),4) ~= 0)
    error('msiq:io47dr:AlignmentCodes', ...
        '14-bit left-aligned waveform codes must be multiples of four.');
end
if isfolder(output_dir) || isfile(output_dir)
    error('msiq:io47dr:OutputExists', ...
        'Output folder already exists and will not be overwritten: %s', output_dir);
end
[parent,~,~] = fileparts(output_dir);
if ~isempty(parent) && ~isfolder(parent), mkdir(parent); end
mkdir(output_dir);
tx_path = fullfile(output_dir, 'tx_iq.mat');
reference_path = fullfile(output_dir, 'reference.mat');
save(tx_path, 'waveform_i16', '-v7');
ref.frame.awg_waveform_length = sample_count;
ref.frame.awg_padded_waveform_length = sample_count;
cfg.project_root = '.';
cfg.profile_path = '';
if ~isstruct(profile), cfg.profile_path = char(string(profile)); end
cfg.code_root = 'code';
cfg.results_root = 'results';
save(reference_path, 'cfg', 'ref', '-v7');
out = struct('status', 'exported', 'output_dir', output_dir, ...
    'tx_path', tx_path, 'reference_path', reference_path, ...
    'sample_count', sample_count, 'capacity_limit_samples', capacity_limit_samples, ...
    'sample_rate_hz', cfg.waveform.awg_sample_rate_hz, ...
    'modulation_order', cfg.waveform.modulation_order, ...
    'waveform_i16', waveform_i16);
end
