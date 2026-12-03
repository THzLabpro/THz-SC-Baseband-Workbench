function fec = build(cfg)
%BUILD Construct an optional DVB-S2 LDPC encoder and decoder.

spec = msiq.fec.specification(cfg);
if ~spec.enabled
    error('msiq:fec:Disabled', ...
        'FEC is disabled. No LDPC matrix or decoder is needed for this profile.');
end
if ~license('test', 'Communication_Toolbox') || ...
        exist('ldpcEncoderConfig', 'file') ~= 2 || ...
        exist('ldpcDecoderConfig', 'file') ~= 2
    error('msiq:fec:ToolboxRequired', ...
        ['fec.enabled=true requires Communications Toolbox. ', ...
        'Set fec.enabled=false for the uncoded student workflow.']);
end
rate = spec.rate_numerator / spec.rate_denominator;
if strcmp(spec.frame_type, 'short')
    H = msiq.fec.short_parity_check(cfg);
else
    if exist('dvbs2ldpc', 'file') ~= 2
        error('msiq:fec:ToolboxRequired', ...
            'Normal DVB-S2 coding requires dvbs2ldpc from Communications Toolbox.');
    end
    H = dvbs2ldpc(rate);
end
fec = struct();
fec.family = cfg.fec.family;
fec.rate = rate;
fec.frame_type = spec.frame_type;
fec.parity_check_matrix = H;
fec.encoder = ldpcEncoderConfig(H);
fec.decoder = ldpcDecoderConfig(H);
fec.codeword_length = fec.encoder.BlockLength;
fec.info_length = fec.encoder.NumInformationBits;
fec.parity_check_count = size(H, 1);
fec.max_iterations = cfg.fec.decoder_max_iterations;
fec.llr_clip = cfg.fec.llr_clip;
end
