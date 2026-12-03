function out = import_47dr_capture(capture_path, reference_path, payload_pair, options)
%IMPORT_47DR_CAPTURE Decode a selected I/Q pair from saved 47DR data.

root = msiq.project_root();
addpath(fullfile(root, 'code'));
addpath(fullfile(root, 'code', 'plotting'));
addpath(fullfile(root, 'code', 'result_management'));
if nargin < 3 || isempty(payload_pair), payload_pair = 'A'; end
if nargin < 4 || isempty(options), options = struct(); end
if isstruct(payload_pair)
    options = payload_pair;
    payload_pair = 'A';
elseif islogical(payload_pair) || ...
        (isnumeric(payload_pair) && isscalar(payload_pair))
    options.show_window = logical(payload_pair);
    payload_pair = 'A';
end
if ~isstruct(options) || ~isscalar(options)
    error('msiq:io47dr:Options', 'Options must be a scalar struct.');
end
options = set_default(options, 'show_window', false);
options = set_default(options, 'output_dir', '');
options = set_default(options, 'adc_channels', []);
payload_pair = upper(char(string(payload_pair)));
capture_path = char(string(capture_path));
reference_path = char(string(reference_path));
if ~isfile(capture_path) || ~isfile(reference_path)
    error('msiq:io47dr:MissingInput', 'Capture and reference files must exist.');
end
reference = load(reference_path, 'cfg', 'ref');
if ~isfield(reference, 'cfg') || ~isfield(reference, 'ref')
    error('msiq:io47dr:Reference', ...
        'The reference MAT file must contain cfg and ref variables.');
end
if ~any(strcmp({reference.ref.pairs.name}, payload_pair))
    error('msiq:io47dr:PayloadPair', ...
        'Payload pair %s does not exist in the selected reference.', payload_pair);
end
[capture, source_format, metadata_path, channels] = ...
    read_capture(capture_path, payload_pair, options.adc_channels);
cfg = reference.cfg;
cfg.project_root = msiq.project_root();
cfg.code_root = fullfile(cfg.project_root, 'code');
cfg.results_root = fullfile(cfg.project_root, 'results');
capture.payload_pair = payload_pair;
[decoded, frame_rows] = msiq.decode_capture(capture, reference.ref, cfg);
if ~decoded.sync_ok || isempty(decoded.primary_streams) || ...
        ~all([decoded.primary_streams.valid])
    error('msiq:io47dr:DecodeFailed', ...
        'Synchronization or complete-frame demodulation failed. Check the capture and matching TX reference.');
end
output_dir = make_output_directory(options.output_dir, payload_pair, capture_path);
source = struct('capture_path', capture_path, ...
    'capture_sha256', msiq.file_sha256(capture_path), ...
    'metadata_path', metadata_path, ...
    'metadata_sha256', msiq.file_sha256(metadata_path), ...
    'reference_path', reference_path, ...
    'reference_sha256', msiq.file_sha256(reference_path), ...
    'source_format', source_format, 'payload_pair', payload_pair, ...
    'adc_channels', channels, 'sample_rate_hz', capture.sample_rate_hz);
write_frame_csv(fullfile(output_dir, 'decode_all_frames.csv'), frame_rows);
frame_path = fullfile(output_dir, 'data', '47dr_decode.mat');
if ~isfolder(fileparts(frame_path)), mkdir(fileparts(frame_path)); end
save(frame_path, 'decoded', 'capture', 'source', 'cfg', 'frame_rows', '-v7');
[~, capture_name] = fileparts(capture_path);
condition = struct('condition_id', sprintf('47DR %s ADC%d/ADC%d', ...
    capture_name, channels(1), channels(2)));
plot = msiq.plotting.demod_dashboard( ...
    fullfile(output_dir, 'overview.png'), capture, decoded, cfg, condition, ...
    logical(options.show_window));
if isempty(options.output_dir)
    Result_Finalize_Run(output_dir, 'completed');
end
out = struct('status', 'decoded', 'output_dir', output_dir, ...
    'decoded', decoded, 'raw', capture, 'source', source, ...
    'frame_rows', frame_rows, 'plot', plot);
end

function [raw, format, metadata_path, adc_channels] = read_capture(path, payload_pair, requested_channels)
[folder, name, extension] = fileparts(path);
if strcmpi(extension, '.csv')
    metadata_path = fullfile(folder, [name, '.json']);
    if ~isfile(metadata_path)
        error('msiq:io47dr:Metadata', ...
            'The CSV capture requires a same-name JSON metadata file.');
    end
    meta = jsondecode(fileread(metadata_path));
    required = {'format','fs_hz','channels','samples'};
    if ~all(isfield(meta, required)) || ...
            ~strcmp(meta.format, '47dr-raw-adc-v2') || ...
            ~isscalar(meta.fs_hz) || meta.fs_hz <= 0 || ...
            isempty(meta.channels) || numel(unique(meta.channels)) ~= numel(meta.channels) || ...
            any(meta.channels < 0 | meta.channels > 7 | meta.channels ~= fix(meta.channels))
        error('msiq:io47dr:Metadata', ...
            'The current CSV metadata must identify the format, sample rate, channels, and sample count.');
    end
    adc_channels = select_channels(double(meta.channels(:).'), ...
        payload_pair, requested_channels);
    positions = zeros(1, 2);
    for index = 1:2
        position = find(double(meta.channels) == adc_channels(index), 1);
        if isempty(position)
            error('msiq:io47dr:ChannelPair', ...
                'The selected payload pair is not present in the CSV channel list.');
        end
        positions(index) = position;
    end
    header = first_line(path);
    expected_header = strjoin(arrayfun(@(channel) sprintf('ADC%d', channel), ...
        double(meta.channels(:).'), 'UniformOutput', false), ',');
    if ~strcmp(strtrim(header), expected_header)
        error('msiq:io47dr:Header', ...
            'CSV channel headings do not match the JSON channel list.');
    end
    values = readmatrix(path, 'NumHeaderLines', 1);
    if size(values,1) ~= double(meta.samples) || ...
            size(values,2) ~= numel(meta.channels) || ...
            any(~isfinite(values(:))) || any(values(:) < -32768 | values(:) > 32764) || ...
            any(values(:) ~= round(values(:))) || any(mod(values(:),4) ~= 0)
        error('msiq:io47dr:Samples', ...
            'CSV dimensions or 14-bit left-aligned ADC codes are invalid.');
    end
    samples = double(values(:,positions))/32768;
    sample_rate = double(meta.fs_hz);
    format = 'csv_json_v2';
else
    if ~strcmpi(extension, '.mat')
        error('msiq:io47dr:CaptureFormat', ...
            'Capture must be a current-format CSV or historical MAT file.');
    end
    same_name = fullfile(folder, [name, '.json']);
    historical_name = fullfile(folder, 'metadata.json');
    if isfile(same_name)
        metadata_path = same_name;
    elseif isfile(historical_name)
        metadata_path = historical_name;
    else
        error('msiq:io47dr:Metadata', ...
            'Historical MAT capture requires its JSON metadata file.');
    end
    meta = jsondecode(fileread(metadata_path));
    if isfield(meta, 'adc_rate_hz')
        sample_rate = double(meta.adc_rate_hz);
    elseif isfield(meta, 'fs_hz')
        sample_rate = double(meta.fs_hz);
    else
        error('msiq:io47dr:Metadata', 'Historical metadata is missing the ADC sample rate.');
    end
    if isfield(meta, 'adc_channels')
        available_channels = double(meta.adc_channels(:).');
    elseif isfield(meta, 'channels')
        available_channels = double(meta.channels(:).');
    else
        error('msiq:io47dr:Metadata', 'Historical metadata is missing ADC channel numbers.');
    end
    if numel(unique(available_channels)) ~= numel(available_channels) || ...
            any(available_channels < 0 | available_channels > 7 | ...
            available_channels ~= fix(available_channels))
        error('msiq:io47dr:Metadata', 'Historical ADC channel numbers are invalid.');
    end
    adc_channels = select_channels(available_channels, payload_pair, requested_channels);
    variables = arrayfun(@(channel) sprintf('adc%d', channel), ...
        adc_channels, 'UniformOutput', false);
    saved = load(path, variables{:});
    if ~all(isfield(saved, variables))
        error('msiq:io47dr:Capture', 'Historical MAT file is missing selected ADC data.');
    end
    i_data = saved.(variables{1});
    q_data = saved.(variables{2});
    if ~isa(i_data, 'int16') || ~isa(q_data, 'int16') || ...
            numel(i_data) ~= numel(q_data) || isempty(i_data) || ...
            any(mod(double(i_data(:)),4) ~= 0) || any(mod(double(q_data(:)),4) ~= 0)
        error('msiq:io47dr:Capture', ...
            'Historical I/Q data must be equal-length 14-bit left-aligned int16 arrays.');
    end
    samples = double([i_data(:), q_data(:)])/32768;
    format = 'historical_mat_json';
end
if ~isscalar(sample_rate) || ~isfinite(sample_rate) || sample_rate <= 0
    error('msiq:io47dr:SampleRate', 'ADC sample rate must be positive and finite.');
end
time = (0:size(samples,1)-1).'/sample_rate;
raw = struct('samples', samples, 'time_axes', [time time], ...
    'sample_rate_hz', sample_rate, 'already_baseband', false, ...
    'architecture', 'single_complex_stream', 'iq_pair', true, ...
    'payload_pair', payload_pair, 'full_scale', 1);
raw.synthetic = isfield(meta, 'synthetic') && isequal(meta.synthetic, true);
if isfield(meta, 'mode') && strcmpi(meta.mode, 'synthetic_offline')
    raw.synthetic = true;
end
raw.adc_channels = adc_channels;
end

function folder = make_output_directory(requested, payload_pair, capture_path)
if ~isempty(requested)
    folder = char(string(requested));
    if isfolder(folder) || isfile(folder)
        error('msiq:io47dr:OutputExists', ...
            'Output directory already exists: %s', folder);
    end
    parent = fileparts(folder);
    if ~isempty(parent) && ~isfolder(parent), mkdir(parent); end
    mkdir(folder);
else
    root = msiq.project_root();
    [~, capture_name] = fileparts(capture_path);
    settings = struct('ProjectRoot', root, ...
        'ResultsRoot', fullfile(root, 'results'), ...
        'OutputCategory', 'analysis', 'RunType', 'analysis', ...
        'ExecutionMode', 'offline_analysis', ...
        'NameParts', {{'47DR', payload_pair, capture_name}}, ...
        'ProjectName', 'THz-SC-Baseband-Workbench', ...
        'TestName', '47DR capture decode', ...
        'EntryPoint', 'SC_Workbench import47dr');
    run = Result_Create_Run(settings);
    folder = run.OutputDir;
end
end

function write_frame_csv(path, rows)
fid = fopen(path, 'w', 'n', 'UTF-8');
if fid < 0, error('msiq:io47dr:CsvWrite', 'Could not create the frame CSV.'); end
cleanup = onCleanup(@() fclose(fid));
headers = fieldnames(rows).';
fprintf(fid, '%s\n', strjoin(headers, ','));
for index = 1:numel(rows)
    row = rows(index);
    values = struct2cell(row).';
    for column = 1:numel(values)
        if ischar(values{column})
            fprintf(fid, '"%s"', strrep(values{column}, '"', '""'));
        elseif islogical(values{column})
            fprintf(fid, '%d', values{column});
        else
            fprintf(fid, '%.15g', values{column});
        end
        if column < numel(values), fprintf(fid, ','); else, fprintf(fid, '\n'); end
    end
end
end

function channels = select_channels(available, payload_pair, requested)
if ~isempty(requested)
    validateattributes(requested, {'numeric'}, ...
        {'vector','numel',2,'integer','>=',0,'<=',7,'finite'});
    channels = double(requested(:).');
elseif numel(available) == 2
    % A two-column capture already supplies its I/Q order independently of
    % the logical reference name. Preserve the metadata's physical channels.
    channels = available;
else
    channels = pair_channels(payload_pair);
end
if numel(unique(channels)) ~= 2 || ~all(ismember(channels, available))
    error('msiq:io47dr:ChannelPair', ...
        'Requested ADC channels must identify two distinct captured channels.');
end
end

function channels = pair_channels(payload_pair)
index = double(upper(payload_pair))-double('A');
if ~isscalar(index) || index < 0 || index > 3
    error('msiq:io47dr:PayloadPair', 'Payload pair must be A, B, C, or D.');
end
channels = [2*index, 2*index+1];
end

function line = first_line(path)
fid = fopen(path, 'r', 'n', 'UTF-8');
if fid < 0, error('msiq:io47dr:CaptureRead', 'Could not read CSV capture.'); end
cleanup = onCleanup(@() fclose(fid));
line = fgetl(fid);
if ~ischar(line), line = ''; end
end

function out = set_default(out, name, value)
if ~isfield(out, name) || isempty(out.(name)), out.(name) = value; end
end

