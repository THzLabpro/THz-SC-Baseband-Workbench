function Result_Save_Mat_Retry(path, data)
%RESULT_SAVE_MAT_RETRY Save a struct MAT file through transient cloud locks.
% DATA fields become top-level variables in the resulting MAT file.

if ~isstruct(data) || ~isscalar(data)
    error('Result_Save_Mat_Retry:InvalidData', 'DATA must be a scalar struct.');
end
parent = fileparts(path);
if ~isfolder(parent), mkdir(parent); end
temp_path = [tempname(parent) '.tmp.mat'];
cleanup = onCleanup(@() delete_if_present(temp_path)); %#ok<NASGU>

save(temp_path, '-struct', 'data', '-v7.3');

max_attempts = 32;
initial_delay_seconds = 0.1;
last_message = '';
last_identifier = '';
for attempt = 1:max_attempts
    [ok, last_message, last_identifier] = movefile(temp_path, path, 'f');
    if ok, return; end
    if attempt < max_attempts
        pause(min(1, initial_delay_seconds * 2^(attempt - 1)));
    end
end

error('Result_Save_Mat_Retry:MoveFailed', ...
    'Cannot replace MAT after %d attempts: %s (%s)', ...
    max_attempts, path, last_message, last_identifier);
end

function delete_if_present(path)
if exist(path, 'file')
    try, delete(path); catch, end
end
end
