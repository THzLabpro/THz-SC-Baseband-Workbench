function results = demo_offline_impairments(output_root)
%DEMO_OFFLINE_IMPAIRMENTS Compare common I/Q impairments without hardware.

root = fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(root, 'code'));
addpath(fullfile(root, 'code', 'plotting'));
addpath(fullfile(root, 'code', 'result_management'));
if nargin < 1 || isempty(output_root)
    output_root = fullfile(root, 'results', 'simulation', ...
        ['impairments_', char(datetime('now','Format','yyyyMMdd_HHmmss'))]);
end
if isfolder(output_root), error('demo_offline_impairments:Exists', 'Output folder already exists.'); end
mkdir(output_root);
cfg = msiq.build_config('sc_sim_qpsk');
[waveforms, ref] = msiq.generate_waveforms(cfg, cfg.experiment.seed_values(1));
conditions = {
    'clean', struct('snr_db', 50);
    'lower_snr', struct('snr_db', 12);
    'carrier_offset', struct('snr_db', 40, 'cfo_hz', 100000);
    'sampling_offset', struct('snr_db', 40, 'sro_ppm', 50);
    'iq_gain_phase', struct('snr_db', 40, ...
        'iq_gain_imbalance_db', 0.8, 'iq_phase_imbalance_deg', 2.0)};
results = repmat(struct('condition', '', 'sync_ok', false, ...
    'pre_fec_ber', NaN, 'evm_rms', NaN, 'mer_db', NaN, ...
    'status', '', 'error', ''), size(conditions,1), 1);
for index = 1:size(conditions,1)
    name = conditions{index,1};
    options = merge_options(cfg.simulation, conditions{index,2});
    options.rng_seed = cfg.experiment.seed_values(1)+index;
    results(index).condition = name;
    try
        raw = msiq.simulate_capture(waveforms, cfg, 'A', options);
        decoded = msiq.decode_capture(raw, ref, cfg);
        condition = struct('condition_id', ['仿真损伤对照 ', name]);
        msiq.plotting.demod_dashboard(...
            fullfile(output_root, [name, '_overview.png']), ...
            raw, decoded, cfg, condition, false);
        stream = decoded.primary_streams(1);
        results(index).sync_ok = decoded.sync_ok;
        results(index).pre_fec_ber = stream.pre_fec_ber;
        results(index).evm_rms = stream.evm_rms;
        results(index).mer_db = stream.mer_db;
        results(index).status = stream.fec.status;
        save(fullfile(output_root, [name, '.mat']), ...
            'raw', 'decoded', 'options', '-v7');
    catch exception
        results(index).status = 'FAILED';
        results(index).error = exception.message;
    end
end
write_results(fullfile(output_root, 'impairment_summary.csv'), results);
fprintf('离线损伤对照结果保存在 %s\n', output_root);
end

function out = merge_options(base, extra)
out = base;
names = fieldnames(extra);
for index = 1:numel(names), out.(names{index}) = extra.(names{index}); end
end

function write_results(path, rows)
fid = fopen(path, 'w', 'n', 'UTF-8');
if fid < 0, error('demo_offline_impairments:SummaryWrite', 'Could not write the summary CSV.'); end
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, 'condition,sync_ok,pre_fec_ber,evm_rms,mer_db,status,error\n');
for index = 1:numel(rows)
    fprintf(fid, '"%s",%d,%.15g,%.15g,%.15g,"%s","%s"\n', ...
        rows(index).condition, rows(index).sync_ok, rows(index).pre_fec_ber, ...
        rows(index).evm_rms, rows(index).mer_db, ...
        strrep(rows(index).status, '"', '""'), ...
        strrep(rows(index).error, '"', '""'));
end
end
