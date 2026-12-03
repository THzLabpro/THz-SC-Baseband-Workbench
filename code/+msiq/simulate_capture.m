function raw = simulate_capture(waveforms, cfg, payload_pair, options)
%SIMULATE_CAPTURE Build one synthetic complex-IQ capture with controlled damage.

if nargin < 3 || isempty(payload_pair), payload_pair = 'A'; end
if nargin < 4 || isempty(options), options = struct(); end
options = defaults(options, struct( ...
    'snr_db', 60, 'cfo_hz', 0, 'sro_ppm', 0, ...
    'channel_gain', 1, 'image_gain', 0, ...
    'iq_gain_imbalance_db', 0, 'iq_phase_imbalance_deg', 0, ...
    'channel_skew_samples', 0, 'time_axis_skew_samples', 0, ...
    'prepend_samples', 0, 'crop_start_samples', 0, ...
    'clip_level', Inf, 'rng_seed', 9001, ...
    'capture_repetitions', 2, 'segment_padding_samples', 0));
if ~strcmpi(waveforms.architecture, 'single_complex_stream') || ...
        size(waveforms.awg_dac_data, 2) ~= 2
    error('msiq:simulation:Architecture', ...
        'Simulation accepts one complex I/Q waveform pair.');
end
if ~strcmpi(payload_pair, 'A')
    error('msiq:simulation:PayloadPair', ...
        'The single-stream profile uses payload pair A.');
end
passband = waveforms.master_dac_data(:,1:2);
passband = repeat_capture_segments(passband, ...
    options.capture_repetitions, options.segment_padding_samples);
rate = waveforms.master_sample_rate_hz;
sample_index = (0:size(passband,1)-1).';
transmitted = complex(passband(:,1), passband(:,2));
i_gain = 10^(options.iq_gain_imbalance_db/20);
q_gain = 10^(-options.iq_gain_imbalance_db/20);
phase = options.iq_phase_imbalance_deg*pi/180;
transmitted = i_gain*real(transmitted) + ...
    1j*q_gain*imag(transmitted)*exp(1j*phase);
received = options.channel_gain*transmitted + ...
    options.image_gain*conj(transmitted);
if abs(options.channel_skew_samples) > 0
    axis_value = (1:numel(received)).';
    received = interp1(axis_value, received, ...
        axis_value-options.channel_skew_samples, 'pchip', 0);
end
received = received .* exp(1j*2*pi*options.cfo_hz/rate*sample_index);
if abs(options.sro_ppm) > 0
    scale = 1 + options.sro_ppm*1e-6;
    output_count = floor((numel(received)-1)*scale)+1;
    source_axis = 1 + (0:output_count-1).'/scale;
    received = interp1((1:numel(received)).', received, source_axis, 'pchip');
end
stream = RandStream('mt19937ar', 'Seed', options.rng_seed);
signal_power = mean(abs(received).^2);
noise_power = signal_power/10^(options.snr_db/10);
noise = sqrt(noise_power/2)*(randn(stream,size(received)) + ...
    1j*randn(stream,size(received)));
received = received + noise;
if options.prepend_samples > 0
    received = [zeros(options.prepend_samples,1); received];
end
if options.crop_start_samples > 0
    first = min(options.crop_start_samples+1, numel(received));
    received = received(first:end);
end
samples = [real(received), imag(received)];
if isfinite(options.clip_level)
    samples = min(max(samples, -options.clip_level), options.clip_level);
end
time = (0:size(samples,1)-1).'/rate;
time_axes = [time, time + options.time_axis_skew_samples/rate];
raw = struct('samples', samples, 'time_axes', time_axes, ...
    'sample_rate_hz', rate, 'already_baseband', false, ...
    'architecture', 'single_complex_stream', 'iq_pair', true, ...
    'payload_pair', 'A', 'full_scale', options.clip_level, ...
    'simulation_options', options);
end

function out = defaults(value, base)
out = base;
names = fieldnames(value);
for k = 1:numel(names), out.(names{k}) = value.(names{k}); end
end

function value = repeat_capture_segments(value, repetitions, padding_samples)
repetitions = max(1,round(double(repetitions)));
padding_samples = max(0,round(double(padding_samples)));
if repetitions == 1
    return;
end
parts = cell(1,2*repetitions-1);
for index = 1:repetitions
    parts{2*index-1} = value;
    if index < repetitions
        parts{2*index} = zeros(padding_samples,size(value,2));
    end
end
value = vertcat(parts{:});
end
