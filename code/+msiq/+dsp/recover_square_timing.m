function [output, info] = recover_square_timing(input, sps)
%RECOVER_SQUARE_TIMING Feed-forward fractional timing, without TX reference.
% Based on square_timing_recovery_single in the supplied 20261116 PAWL
% reference. Preserve the coordinate map; do not silently drop two symbols.
% Estimates one fixed phase for this window, not sample-rate drift.
assert(isvector(input) && numel(input)>32 && sps==2);
input=input(:); internal_sps=8;
% No timing exists for an all-zero capture. Keep the samples so the
% synchronizer reports its normal no-signal failure, rather than a DSP assert.
if ~any(input)
    output=input;
    info=struct('applied',false,'output_origin_input_samples',0, ...
        'method','square_law_feedforward','reason','zero_energy', ...
        'input_samples',numel(input),'output_samples',numel(input), ...
        'payload_reference_used',false);
    return;
end
up=resample(input,internal_sps,sps);
n=(0:numel(up)-1)'; power=abs(up).^2;
tone=sum(power.*exp(-1j*2*pi*n/internal_sps));
strength=abs(tone)/max(sum(power),eps);
assert(isfinite(strength) && strength>100*eps,'Timing tone is undefined.');
phase=-angle(tone)/(2*pi);
shift=phase*sps;
original=(1:numel(input))';
query=1+(original-1)*internal_sps/sps+phase*internal_sps;
keep=query>=1 & query<=numel(up);
output=interp1((1:numel(up))',up,query(keep),'cubic');
assert(all(isfinite(output)));
info=struct('applied',true,'method','square_law_feedforward', ...
    'timing_offset_symbols',phase,'timing_offset_samples',shift, ...
    'output_origin_input_samples',original(find(keep,1))-1+shift, ...
    'tone_strength',strength,'internal_samples_per_symbol',internal_sps, ...
    'input_samples',numel(input),'output_samples',numel(output), ...
    'payload_reference_used',false);
end
