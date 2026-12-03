function H = short_parity_check(cfg)
%SHORT_PARITY_CHECK Read licensed, local MathWorks data with public APIs.
% Do not redistribute the support MAT file in this repository.
path = msiq.fec.resolve_short_matrix(cfg);
data = load(path, 'PT_8_9_S');
ij = double(data.PT_8_9_S);
H = logical(sparse(ij(:,1), ij(:,2), 1, 1800, 16200));
end
