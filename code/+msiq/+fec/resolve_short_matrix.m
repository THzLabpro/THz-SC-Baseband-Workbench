function path = resolve_short_matrix(cfg, options)
%RESOLVE_SHORT_MATRIX Find the licensed local data; optionally install it.
% The repository contains only this installer, never the MathWorks data.
if nargin < 1 || isempty(cfg), cfg = struct(); end
if nargin < 2 || isempty(options), options = struct(); end
if ~isstruct(options) || ~isscalar(options)
    error('msiq:fec:ShortMatrixOptions', 'Options must be one struct.');
end
allow_download = logical(field_or(options, 'allow_download', false));
if ~isscalar(allow_download)
    error('msiq:fec:ShortMatrixOptions', 'allow_download must be scalar.');
end
candidate = '';
if isstruct(cfg) && isfield(cfg, 'fec') && isstruct(cfg.fec) && ...
        isfield(cfg.fec, 'matrix_file') && ~isempty(cfg.fec.matrix_file)
    candidate = char(string(cfg.fec.matrix_file));
elseif ~isempty(getenv('MSIQ_DVBS2_MATRIX_FILE'))
    candidate = getenv('MSIQ_DVBS2_MATRIX_FILE');
end
if ~isempty(candidate)
    if ~isfile(candidate)
        error('msiq:fec:ShortMatrixMissing', ...
            '指定的短帧 LDPC 数据文件不存在，请检查本机路径。');
    end
    verify_hash(candidate);
    path = candidate;
    return;
end
if isfield(options, 'cache_root') && ~isempty(options.cache_root)
    cache_root = char(string(options.cache_root));
else
    cache_root = default_cache_root();
end
if isempty(cache_root) || ~is_absolute_path(cache_root)
    error('msiq:fec:ShortMatrixOptions', 'Cache root must be an absolute path.');
end
candidate = fullfile(cache_root, 's2xLDPCParityMatrices', ...
    'dvbs2xLDPCParityMatrices.mat');
if isfile(candidate)
    verify_hash(candidate);
    path = candidate;
    return;
end
if ~allow_download
    error('msiq:fec:ShortMatrixMissing', ...
        ['fec.enabled=true 的短帧模式需要本机已安装并核验的短帧校验矩阵。', ...
        '请在 fec.matrix_file 指定该文件。默认未编码流程不需要此文件。']);
end
if license('test', 'Satellite_Comm_Toolbox') ~= 1
    error('msiq:fec:ShortMatrixLicense', ...
        '首次下载短帧数据需要本机具有 Satellite Communications Toolbox 许可。');
end
if ~isfolder(cache_root), mkdir(cache_root); end
temporary = tempname(cache_root);
mkdir(temporary);
cleanup = onCleanup(@() remove_temporary(temporary, cache_root)); %#ok<NASGU>
archive = char(string(field_or(options, 'source_archive', '')));
if isempty(archive)
    archive = fullfile(temporary, 's2xLDPCParityMatrices.zip');
    url = 'https://ssd.mathworks.com/supportfiles/spc/satcom/DVB/s2xLDPCParityMatrices.zip';
    try
        websave(archive, url, weboptions('Timeout', 120));
    catch exception
        error('msiq:fec:ShortMatrixDownload', ...
            '从 MathWorks 下载短帧数据失败：%s', exception.message);
    end
elseif ~isfile(archive)
    error('msiq:fec:ShortMatrixMissing', '找不到指定的短帧数据压缩包。');
end
try
    unzip(archive, temporary);
catch exception
    error('msiq:fec:ShortMatrixDownload', ...
        'MathWorks 短帧数据压缩包无法解压：%s', exception.message);
end
extracted = fullfile(temporary, 's2xLDPCParityMatrices', ...
    'dvbs2xLDPCParityMatrices.mat');
if ~isfile(extracted)
    error('msiq:fec:ShortMatrixDownload', ...
        'MathWorks 压缩包中没有预期的短帧数据文件。');
end
verify_hash(extracted);
folder = fileparts(candidate);
if ~isfolder(folder), mkdir(folder); end
if isfile(candidate)
    verify_hash(candidate);
else
    [ok, message] = movefile(extracted, candidate);
    if ~ok
        error('msiq:fec:ShortMatrixInstall', ...
            '保存短帧数据失败：%s', message);
    end
end
% Retain the official archive locally with its accompanying license text.
saved_archive = fullfile(cache_root, 's2xLDPCParityMatrices.zip');
if ~isfile(saved_archive), copyfile(archive, saved_archive); end
path = candidate;
end

function verify_hash(path)
fid = fopen(path, 'rb');
if fid < 0
    error('msiq:fec:ShortMatrixRead', '无法读取短帧数据文件。');
end
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
digest = msiq.sha256_bytes(fread(fid, Inf, '*uint8'));
expected = 'D5BBCBE41183707A806CD9928A1D90EEAF06C8B273B482175121C6F02258A941';
if ~strcmpi(digest, expected)
    error('msiq:fec:ShortMatrixHash', ...
        '短帧数据文件与已核验的 MathWorks 官方版本不一致，未加载。');
end
end

function root = default_cache_root()
if ispc
    base = getenv('LOCALAPPDATA');
else
    base = getenv('HOME');
end
if isempty(base) || ~is_absolute_path(base)
    error('msiq:fec:ShortMatrixHome', ...
        '无法定位当前用户的数据目录，请显式配置短帧数据文件路径。');
end
if ispc
    root = fullfile(base, 'msiq', 'MathWorksSupport');
else
    root = fullfile(base, '.cache', 'msiq', 'MathWorksSupport');
end
end

function value = is_absolute_path(path)
if ispc
    value = ~isempty(regexp(path, '^[A-Za-z]:[\\/]|^\\\\', 'once'));
else
    value = startsWith(path, filesep);
end
end

function remove_temporary(path, root)
if isfolder(path) && startsWith(lower(path), [lower(root), filesep])
    try
        rmdir(path, 's');
    catch
        % Keep the original download or verification error.
    end
end
end

function value = field_or(data, name, fallback)
value = fallback;
if isfield(data, name) && ~isempty(data.(name))
    value = data.(name);
end
end
