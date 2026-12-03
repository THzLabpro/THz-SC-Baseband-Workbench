function report = run_self_check()
%RUN_SELF_CHECK Verify uncoded QPSK/16QAM and 47DR file workflows offline.

original_path = path;
path_cleanup = onCleanup(@() path(original_path));
restoredefaultpath;
rehash toolboxcache;
root = fileparts(mfilename('fullpath'));
addpath(fullfile(root, 'code'));
addpath(fullfile(root, 'code', 'plotting'));
addpath(fullfile(root, 'code', 'result_management'));
assert_repo_function_paths(root);
task_dir = tempname(tempdir);
mkdir(task_dir);
try

    fprintf('Checking uncoded offline modulation loops...\n');
    check_offline_profile('sc_sim_qpsk', 470101);
    check_offline_profile('47dr_16qam_loopback', 470102);
    entry_simulation = SC_Workbench('simulate', 'sc_sim_qpsk', 470106, ...
        fullfile(task_dir, 'workbench_runs'));
    assert(strcmp(entry_simulation.status, 'completed') && ...
        entry_simulation.decoded.pass, 'SC_Workbench simulation entry failed.');

    fprintf('Checking aligned 47DR transmitter exports...\n');
    qpsk_export = SC_Workbench('export47dr', '47dr_qpsk_loopback', 470103, ...
        fullfile(task_dir, 'workbench_exports'));
    qam16_export = msiq.export_47dr_waveform( ...
        '47dr_16qam_loopback', fullfile(task_dir, 'export_16qam'), 470104);
    check_export(qpsk_export);
    check_export(qam16_export);
    fractional_profile = msiq.build_config(struct('waveform', ...
        struct('master_sample_rate_hz', 5e9)));
    fractional_export = msiq.export_47dr_waveform(fractional_profile, ...
        fullfile(task_dir, 'fractional_export'), 470109);
    check_export(fractional_export);
    fractional_ref = load(fractional_export.reference_path, 'cfg', 'ref');
    ideal_length = fractional_ref.ref.frame.symbol_count*9.8e9/ ...
        fractional_ref.cfg.waveform.symbol_rate_hz;
    assert(ideal_length ~= round(ideal_length) && ...
        fractional_export.sample_count == 32*ceil(ideal_length/32), ...
        'Fractional frame length did not round upward to the next 32 samples.');
    try
        msiq.export_47dr_waveform('47dr_qpsk_loopback', ...
            fullfile(task_dir, 'oversized_export'), 470110, 32);
        error('run_self_check:CapacityMissing', 'Oversized export was accepted.');
    catch exception
        if ~strcmp(exception.identifier, 'msiq:io47dr:Capacity')
            rethrow(exception);
        end
    end

    fprintf('Creating current and historical synthetic captures...\n');
    tx = load(qpsk_export.tx_path, 'waveform_i16');
    reference = load(qpsk_export.reference_path, 'cfg', 'ref');
    [codes_i, codes_q] = make_adc_capture(tx.waveform_i16, ...
        qpsk_export.sample_rate_hz, 5e9, 3, 233, 470105);
    current_dir = fullfile(task_dir, 'current');
    legacy_dir = fullfile(task_dir, 'legacy');
    mkdir(current_dir);
    mkdir(legacy_dir);
    current_csv = fullfile(current_dir, 'capture.csv');
    write_current_capture(current_csv, [codes_i codes_q], [0 1]);
    legacy_capture = fullfile(legacy_dir, 'capture.mat');
    adc2 = codes_i; adc3 = codes_q;
    save(legacy_capture, 'adc2', 'adc3', '-v7');
    legacy_meta = struct('adc_rate_hz', 5e9, 'adc_channels', [2,3], ...
        'mode', 'synthetic_offline', 'completed', true, ...
        'samples', numel(adc2));
    write_json(fullfile(legacy_dir, 'metadata.json'), legacy_meta);

    fprintf('Checking CSV/JSON and MAT/JSON receive paths...\n');
    current_out = SC_Workbench('import47dr', current_csv, ...
        qpsk_export.reference_path, 'A', ...
        struct('output_dir', fullfile(task_dir, 'current_result')));
    legacy_out = msiq.import_47dr_capture(legacy_capture, ...
        qpsk_export.reference_path, 'A', ...
        struct('output_dir', fullfile(task_dir, 'legacy_result')));
    check_import(current_out, 3);
    check_import(legacy_out, 3);
    assert(isequal(legacy_out.source.adc_channels, [2 3]), ...
        'Historical physical ADC channels were not preserved.');

    fprintf('Checking 16QAM through the current 47DR capture format...\n');
    tx16 = load(qam16_export.tx_path, 'waveform_i16');
    [qam_i, qam_q] = make_adc_capture(tx16.waveform_i16, ...
        qam16_export.sample_rate_hz, 5e9, 3, 233, 470108);
    qam_csv = fullfile(task_dir, 'qam16.csv');
    write_current_capture(qam_csv, [qam_i qam_q], [0 1]);
    qam_out = msiq.import_47dr_capture(qam_csv, qam16_export.reference_path, 'A', ...
        struct('output_dir', fullfile(task_dir, 'qam16_result')));
    check_import(qam_out, 3);

    fprintf('Checking logical reference and physical ADC channel selection...\n');
    ref = reference.ref;
    cfg = reference.cfg;
    ref.pairs(1).name = 'B';
    pair_b_reference = fullfile(task_dir, 'reference_b.mat');
    save(pair_b_reference, 'cfg', 'ref', '-v7');
    multichannel_csv = fullfile(task_dir, 'multichannel.csv');
    write_current_capture(multichannel_csv, ...
        [zeros(size(codes_i)), zeros(size(codes_q)), codes_i, codes_q], [0 1 2 3]);
    pair_b_out = msiq.import_47dr_capture(multichannel_csv, pair_b_reference, 'B', ...
        struct('output_dir', fullfile(task_dir, 'pair_b_result')));
    check_import(pair_b_out, 3);
    explicit_out = msiq.import_47dr_capture(multichannel_csv, ...
        qpsk_export.reference_path, 'A', struct('adc_channels', [2 3], ...
        'output_dir', fullfile(task_dir, 'explicit_adc_result')));
    check_import(explicit_out, 3);
    assert(isequal(pair_b_out.source.adc_channels, [2 3]) && ...
        isequal(explicit_out.source.adc_channels, [2 3]), ...
        'Logical payload or explicit physical channel selection failed.');

    fprintf('Checking all-frame decoding after raw-input SRO correction...\n');
    [sro_i, sro_q] = make_adc_capture(tx.waveform_i16, ...
        qpsk_export.sample_rate_hz, 5e9, 10, 233, 470107, 750);
    sro_csv = fullfile(task_dir, 'sro_capture.csv');
    write_current_capture(sro_csv, [sro_i sro_q], [0 1]);
    sro_out = msiq.import_47dr_capture(sro_csv, qpsk_export.reference_path, 'A', ...
        struct('output_dir', fullfile(task_dir, 'sro_result')));
    check_import(sro_out, 10);
    assert(sro_out.decoded.synchronization.sro_applied, ...
        'The SRO regression did not exercise raw-input correction.');
    assert(abs(sro_out.decoded.synchronization.sro_ppm-750) < 40, ...
        'Estimated SRO deviates from the synthetic input.');
    period = qpsk_export.sample_count*5e9/qpsk_export.sample_rate_hz*(1+750e-6);
    assert(all(abs(diff([sro_out.frame_rows.selected_raw_start])-period) < 25), ...
        'SRO-corrected frame coordinates do not map back to the ADC axis.');

    fprintf('Checking the five-condition impairment example...\n');
    addpath(fullfile(root, 'examples'));
    impairments = demo_offline_impairments(fullfile(task_dir, 'impairments'));
    assert(numel(impairments) == 5 && all([impairments.sync_ok]) && ...
        all(cellfun(@isempty, {impairments.error})) && ...
        all(isfinite([impairments.mer_db])), ...
        'The impairment example did not complete all five conditions.');

    fprintf('Checking bundled synthetic sample...\n');
    sample_dir = fullfile(root, 'examples', 'sample_47dr_qpsk');
    sample_csv = fullfile(sample_dir, 'capture.csv');
    sample_ref = fullfile(sample_dir, 'reference.mat');
    assert(isfile(sample_csv) && isfile(sample_ref), ...
        'Synthetic sample files are missing.');
    sample_result = msiq.import_47dr_capture(sample_csv, sample_ref, 'A', ...
        struct('output_dir', fullfile(task_dir, 'sample_result')));
    check_import(sample_result, 2);
    assert(sample_result.raw.synthetic, 'Bundled sample lost its synthetic origin.');
    assert(strcmp(sample_result.plot.source_kind, '仿真'), ...
        'Bundled sample dashboard must identify its synthetic origin.');
    bytes = recursive_file_bytes(sample_dir);
    assert(bytes < 3*1024*1024, 'Bundled synthetic sample exceeds 3 MB.');

    report = struct('status', 'PASS', 'uncoded_qpsk', 'PASS', ...
        'uncoded_16qam', 'PASS', 'export_qpsk', qpsk_export.sample_count, ...
        'export_16qam', qam16_export.sample_count, ...
        'csv_json', 'PASS', 'csv_json_16qam', 'PASS', 'historical_mat_json', 'PASS', ...
        'full_frame_csv_png', 'PASS', 'sample_decode', 'PASS', ...
        'logical_physical_channels', 'PASS', 'sro_all_frames', 'PASS', ...
        'impairment_example', 'PASS', ...
        'sample_bytes', bytes);
    fprintf(['PASS: QPSK, 16QAM, 47DR exports, both capture formats, ', ...
        'all-frame CSV, nine-panel PNG, and bundled synthetic sample.\n']);
catch exception
    fprintf(2, 'Self-check failed. Diagnostic files were retained at %s\n', task_dir);
    rethrow(exception);
end
remove_task_directory(task_dir);
clear path_cleanup
end

function assert_repo_function_paths(root)
functions = {'msiq.build_config','msiq.generate_waveforms', ...
    'msiq.decode_capture','msiq.simulate_capture', ...
    'msiq.export_47dr_waveform','msiq.import_47dr_capture', ...
    'msiq.fec.encode_payload','msiq.fec.decode_soft', ...
    'msiq.dsp.prepare_capture','msiq.dsp.synchronize_single_wz', ...
    'msiq.dsp.equalize_single_wz','msiq.dsp.pilot_track', ...
    'msiq.dsp.correct_raw_sro','msiq.dsp.precompensate_tx_sro', ...
    'msiq.dsp.recover_square_timing','msiq.plotting.demod_dashboard', ...
    'Test_Project_IQ_Demod_Layout','Result_Create_Run', ...
    'Result_Finalize_Run','Result_Open_File_Retry'};
for index = 1:numel(functions)
    resolved = which(functions{index});
    assert(~isempty(resolved) && startsWith(lower(resolved), ...
        lower([root, filesep])), ...
        'Function %s did not resolve inside this repository.', functions{index});
end
end

function check_offline_profile(profile, seed)
cfg = msiq.build_config(profile);
[waveforms, ref] = msiq.generate_waveforms(cfg, seed);
options = struct('snr_db', 80, 'cfo_hz', 0, 'sro_ppm', 0, ...
    'channel_gain', 1, 'image_gain', 0, ...
    'iq_gain_imbalance_db', 0, 'iq_phase_imbalance_deg', 0, ...
    'prepend_samples', 257, 'clip_level', 1.1, 'rng_seed', seed);
raw = msiq.simulate_capture(waveforms, cfg, 'A', options);
decoded = msiq.decode_capture(raw, ref, cfg);
assert(decoded.sync_ok, '%s did not synchronize.', profile);
stream = decoded.primary_streams(1);
assert(stream.valid && stream.pre_fec_bit_error_count == 0 && ...
    stream.pre_fec_bit_count > 0 && stream.pre_fec_ber == 0, ...
    '%s did not achieve a zero-error uncoded loopback.', profile);
assert(isfinite(stream.evm_rms) && isfinite(stream.mer_db), ...
    '%s did not return MER and EVM.', profile);
end

function check_export(exported)
loaded = load(exported.tx_path, 'waveform_i16');
reference = load(exported.reference_path, 'cfg', 'ref');
assert(isa(loaded.waveform_i16, 'int16') && size(loaded.waveform_i16,2) == 2, ...
    'Exported I/Q data must be two int16 columns.');
assert(mod(size(loaded.waveform_i16,1),32) == 0 && ...
    size(loaded.waveform_i16,1) == exported.sample_count && ...
    exported.sample_count <= exported.capacity_limit_samples, ...
    'Exported waveform alignment or capacity is invalid.');
assert(all(mod(double(loaded.waveform_i16(:)),4) == 0), ...
    'Exported codes are not 14-bit left aligned.');
assert(isfield(reference.cfg, 'waveform') && isfield(reference.ref, 'frame'), ...
    'Reference file must contain cfg and ref.');
header = read_bytes(exported.tx_path, 128);
assert(contains(char(header), 'MATLAB 5.0 MAT-file'), ...
    'TX MAT file is not a MATLAB v7-compatible MAT file.');
end

function [codes_i, codes_q] = make_adc_capture(waveform_i16, fs_awg, fs_adc, repetitions, delay, seed, sro_ppm)
if nargin < 7, sro_ppm = 0; end
iq = complex(double(waveform_i16(:,1)), double(waveform_i16(:,2)))/32768;
played = repmat(iq, repetitions, 1);
[p, q] = rat(fs_adc/fs_awg, 1e-12);
received = resample(played, p, q);
if sro_ppm ~= 0
    scale = 1+sro_ppm*1e-6;
    query = 1+(0:floor((numel(received)-1)*scale)).'/scale;
    received = interp1((1:numel(received)).', received, query, 'pchip');
end
received = [zeros(delay,1); received; zeros(400,1)];
stream = RandStream('mt19937ar', 'Seed', seed);
noise = 2e-6*(randn(stream,size(received)) + 1j*randn(stream,size(received)));
received = received + noise;
codes_i = int16(4*round(max(min(real(received),1),-1)*8191));
codes_q = int16(4*round(max(min(imag(received),1),-1)*8191));
end

function write_current_capture(path, codes, channels)
fid = fopen(path, 'w', 'n', 'UTF-8');
if fid < 0, error('run_self_check:CaptureWrite', 'Could not create synthetic CSV.'); end
cleanup = onCleanup(@() fclose(fid));
names = arrayfun(@(channel) sprintf('ADC%d',channel), channels, 'UniformOutput',false);
fprintf(fid, '%s\n', strjoin(names, ','));
row_format = [strjoin(repmat({'%d'},1,numel(channels)), ','), '\n'];
fprintf(fid, row_format, double(codes).');
metadata = struct('format', '47dr-raw-adc-v2', 'fs_hz', 5e9, ...
    'channels', channels, 'samples', size(codes,1), ...
    'trigger', 'synthetic_offline', 'cap_tx_word', 0, ...
    'synthetic', true, 'provenance', 'synthetic_offline_simulation');
[folder, name] = fileparts(path);
write_json(fullfile(folder, [name, '.json']), metadata);
end

function write_json(path, value)
fid = fopen(path, 'w', 'n', 'UTF-8');
if fid < 0, error('run_self_check:MetadataWrite', 'Could not create metadata JSON.'); end
cleanup = onCleanup(@() fclose(fid));
fwrite(fid, jsonencode(value), 'char');
fprintf(fid, '\n');
end

function check_import(result, expected_frames)
stream = result.decoded.primary_streams(1);
assert(result.decoded.sync_ok && stream.valid && ...
    stream.pre_fec_bit_error_count == 0 && stream.pre_fec_ber == 0, ...
    'Synthetic 47DR capture did not decode with zero uncoded bit errors.');
assert(numel(result.frame_rows) == expected_frames && all([result.frame_rows.valid]) && ...
    all([result.frame_rows.pre_fec_bit_error_count] == 0), ...
    'All-frame decode did not pass for every distinct complete frame.');
assert(all(isfinite([result.frame_rows.selected_raw_start])) && ...
    all(diff([result.frame_rows.processing_start_sample]) > 0), ...
    'Frame coordinates are missing, repeated, or out of order.');
csv_path = fullfile(result.output_dir, 'decode_all_frames.csv');
png_path = fullfile(result.output_dir, 'overview.png');
assert(isfile(csv_path) && dir(csv_path).bytes > 100, ...
    'Full-frame CSV is missing or empty.');
csv = readtable(csv_path, 'TextType', 'string');
assert(height(csv) == expected_frames && ...
    all(ismember({'post_fec_ber','block_count','block_error_count'}, ...
    csv.Properties.VariableNames)), 'Full-frame CSV row count or metrics are incomplete.');
assert(isfile(png_path) && dir(png_path).bytes > 1000, ...
    'Nine-panel overview PNG is missing or empty.');
end

function bytes = recursive_file_bytes(folder)
listing = dir(fullfile(folder, '**', '*'));
listing = listing(~[listing.isdir]);
bytes = sum([listing.bytes]);
end

function data = read_bytes(path, count)
fid = fopen(path, 'rb');
if fid < 0, error('run_self_check:FileRead', 'Could not inspect MAT file.'); end
cleanup = onCleanup(@() fclose(fid));
data = fread(fid, count, '*uint8').';
end

function remove_task_directory(path)
% Verify this exclusive temporary tree using native filesystem attributes.
quoted = strrep(path, '''', '''''');
script = sprintf([ ...
    '$ErrorActionPreference=''Stop''; $target=Get-Item -LiteralPath ''%s''; ', ...
    '$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()); ', ...
    'if(-not $target.FullName.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)){throw ''Unexpected cleanup path''}; ', ...
    '$items=@($target)+@(Get-ChildItem -Force -LiteralPath $target.FullName -Recurse); ', ...
    'foreach($item in $items){if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.LinkType){throw ''Linked cleanup item''}}; ', ...
    'Remove-Item -LiteralPath $target.FullName -Recurse -Force; ', ...
    'if(Test-Path -LiteralPath ''%s''){throw ''Temporary cleanup failed''}'], quoted, quoted);
[status, message] = system(['powershell -NoProfile -NonInteractive -Command "', script, '"']);
assert(status == 0, 'Self-check temporary cleanup failed: %s', message);
end
