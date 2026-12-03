function details = demod_dashboard(output_path, raw, decoded, cfg, condition, show_window)
%DEMOD_DASHBOARD Render one single-stream complex-IQ result.

if nargin < 6, show_window = false; end
root = msiq.project_root();
addpath(fullfile(root, 'code'));
addpath(fullfile(root, 'code', 'plotting'));
addpath(fullfile(root, 'code', 'result_management'));
if ~strcmpi(decoded.architecture, 'single_complex_stream')
    error('msiq:plot:Architecture', ...
        'The public dashboard accepts one complex I/Q stream.');
end
details = draw_complex_iq(output_path, raw, decoded, cfg, condition, show_window);
end

function draw_raw_waveform(fig, position, raw, decoded, cfg, style)
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', position);
samples = double(raw.samples);
index = display_index(size(samples,1), 16000);
if isfield(raw, 'time_axes') && ~isempty(raw.time_axes)
    time_us = 1e6*double(raw.time_axes(index,1));
else
    time_us = 1e6*(index(:)-1)/double(raw.sample_rate_hz);
end
hold(ax, 'on');
for channel = 1:min(2,size(samples,2))
    names = {'I','Q'};
    display_name = names{channel};
    if isfield(raw, 'adc_channels')
        display_name = sprintf('%s ADC%d', display_name, raw.adc_channels(channel));
    end
    plot(ax, time_us, real(samples(index,channel)), ...
        'Color', style.Colors(channel,:), 'LineWidth', 0.65, ...
        'DisplayName', display_name);
end
hold(ax, 'off');
title(ax, '1 原始采集波形', 'FontWeight', 'bold');
xlabel(ax, '时间 (us)');
ylabel(ax, '归一化幅度');
legend(ax, 'Location', 'northwest', 'Box', 'off', 'FontSize', 7.5);
alignment = decoded.preparation.alignment.offset_samples;
note = sprintf('Fs %.3f GSa/s | N %d | I/Q时轴偏移 %s sample', ...
    raw.sample_rate_hz/1e9, size(samples,1), compact_vector(alignment, '%.3f'));
text(ax, 0.99, 0.04, note, 'Units', 'normalized', ...
    'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom', ...
    'FontName', style.FontName, 'FontSize', 7.2, ...
    'BackgroundColor', 'w', 'Margin', 2, 'Interpreter', 'none', 'Tag','demod_raw_note');
apply_style(ax, style);
end

function draw_relative_psd(fig, position, raw, cfg, style)
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', position);
samples = double(raw.samples);
if size(samples,2) ~= 2 || ~isreal(samples)
    error('msiq:plot:RawIqPair', 'Raw capture must contain real-valued I and Q columns.');
end
samples = complex(samples(:,1), samples(:,2));
count = min(size(samples,1), 262144);
if count < 256
    placeholder(ax, '样点不足，无法计算PSD', style);
    return;
end
samples = samples(1:count,:);
window_count = min(4096, count);
nfft = 4096;
spectra = cell(1,min(2,size(samples,2)));
frequency = [];
peak = 0;
for channel = 1:numel(spectra)
    [spectra{channel}, frequency] = pwelch(samples(:,channel), ...
        hann(window_count,'periodic'), floor(window_count/2), nfft, ...
        raw.sample_rate_hz, 'centered');
    peak = max(peak, max(spectra{channel}));
end
hold(ax, 'on');
for channel = 1:numel(spectra)
    relative = 10*log10(max(spectra{channel},realmin)/max(peak,realmin));
    display_name = 'I+jQ';
    plot(ax, frequency/1e9, relative, 'Color', style.Colors(channel,:), ...
        'LineWidth', 1.0, 'DisplayName', display_name);
end
hold(ax, 'off');
title(ax, '2 输入复基带相对PSD', 'FontWeight', 'bold');
xlabel(ax, '频率 (GHz)');
ylabel(ax, '相对PSD (dB)');
ylim(ax, [-80 5]);
legend(ax, 'Location', 'best', 'Box', 'off', 'FontSize', 7.5);
apply_style(ax, style);
end

function draw_baseband_preview(fig, position, decoded, style)
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', position);
preview = decoded.preparation.baseband_preview;
if isempty(preview)
    placeholder(ax, '无RRC后复基带预览', style);
    return;
end
hold(ax, 'on');
for channel = 1:min(2,size(preview,2))
    plot(ax, real(preview(:,channel)), imag(preview(:,channel)), '.', ...
        'Color', style.Colors(channel,:), 'MarkerSize', 2.2, ...
        'DisplayName', sprintf('RX%d',channel));
end
hold(ax, 'off');
axis(ax, 'equal');
title(ax, '3 RRC后复基带 I/Q', 'FontWeight', 'bold');
xlabel(ax, 'I');
ylabel(ax, 'Q');
legend(ax, 'Location', 'best', 'Box', 'off', 'FontSize', 7.0);
apply_style(ax, style);
end

function draw_sync_trace(fig, position, decoded, style)
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', position);
sync = decoded.synchronization;
metric = sync.sync_metric_trace(:);
if isempty(metric)
    placeholder(ax, '无同步相关曲线', style);
    return;
end
plot(ax, (1:numel(metric)).', metric, 'Color', style.Colors(1,:), ...
    'LineWidth', 0.8);
hold(ax, 'on');
peaks = sync.sync_peak_locations(:);
peaks = peaks(peaks >= 1 & peaks <= numel(metric));
if ~isempty(peaks)
    plot(ax, peaks, metric(peaks), 'o', 'Color', style.Colors(2,:), ...
        'MarkerFaceColor', 'w', 'MarkerSize', 4, 'LineWidth', 1.0);
end
hold(ax, 'off');
title(ax, '4 重复ZC同步峰', 'FontWeight', 'bold');
xlabel(ax, '符号起点');
ylabel(ax, '归一化相关和');
note = sprintf(['选中 %d | frame %d\nmetric %.3f | CFO %.3f kHz\n', ...
    'SRO %.3f ppm | 完整帧 %d'], sync.sync_start_symbol, ...
    sync.frame_start_symbol, sync.sync_metric, reported_cfo(sync)/1e3, ...
    sync.sro_ppm, sync.complete_frames);
text(ax, 0.98, 0.95, note, 'Units', 'normalized', ...
    'HorizontalAlignment', 'right', 'VerticalAlignment', 'top', ...
    'FontName', style.FontName, 'FontSize', 7.0, ...
    'BackgroundColor', 'w', 'EdgeColor', [0.75 0.75 0.75], ...
    'Margin', 3, 'Interpreter', 'none', 'Tag','demod_sync_note');
apply_style(ax, style);
end

function draw_equalizer_panel(fig, position, decoded, style)
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', position);
if isfield(decoded.primary_equalizer, 'training_timing_offsets_samples')
    offsets = decoded.primary_equalizer.training_timing_offsets_samples;
    nmse = decoded.primary_equalizer.training_timing_nmse;
    plot(ax, offsets, 10*log10(nmse+eps), 'o-', ...
        'Color', style.Colors(1,:), 'MarkerFaceColor', 'w', ...
        'MarkerSize', 3.5, 'LineWidth', 1.0);
    best_offset = decoded.primary_equalizer.training_timing_offset_samples;
    best_nmse = decoded.primary_equalizer.training_nmse;
    title(ax, {'5 WZ WL-FSE训练', ...
        sprintf('best %+d sample, %.2f dB',best_offset,10*log10(best_nmse+eps))}, ...
        'FontWeight', 'bold', 'FontSize', 8.0);
    xlabel(ax, '定时偏移 (sample)');
    ylabel(ax, '训练NMSE (dB)');
    apply_style(ax, style);
    return;
end
placeholder(ax, '均衡训练结果未保存', style);
end

function draw_pilot_tracking(fig, position, decoded, style)
ax = axes('Parent', fig, 'Units', 'normalized', 'Position', position);
streams = decoded.primary_streams;
yyaxis(ax, 'left');
hold(ax, 'on');
for stream = 1:numel(streams)
    phase = streams(stream).tracking.phase_track(:)*180/pi;
    index = display_index(numel(phase), 1200);
    plot(ax, index, phase(index), 'Color', style.Colors(stream,:), ...
        'LineStyle', style.LineStyles{stream}, 'LineWidth', 0.9);
end
hold(ax, 'off');
ylabel(ax, '相位校正 (deg)');
yyaxis(ax, 'right');
hold(ax, 'on');
for stream = 1:numel(streams)
    amplitude = streams(stream).tracking.amplitude_track(:);
    index = display_index(numel(amplitude), 1200);
    plot(ax, index, amplitude(index), 'Color', style.Colors(stream,:), ...
        'LineStyle', ':', 'LineWidth', 0.9);
end
hold(ax, 'off');
ylabel(ax, '幅度校正');
xlabel(ax, '帧内符号');
pilot_evm = arrayfun(@(value) 100*value.tracking.pilot_evm, streams);
title(ax, {'6 分布式导频跟踪', ...
    sprintf('pilot EVM %s %%',compact_vector(pilot_evm,'%.2f'))}, ...
    'FontWeight', 'bold', 'FontSize', 8.2);
tracking_note = '蓝=相位 | 橙=幅度';
text(ax, 0.02, 0.03, tracking_note, ...
    'Units', 'normalized', 'HorizontalAlignment', 'left', ...
    'VerticalAlignment', 'bottom', 'FontName', style.FontName, ...
    'FontSize', 6.4, 'Color', [0.20 0.20 0.20], ...
    'BackgroundColor', 'w', 'Margin', 2, 'Interpreter', 'none');
apply_style(ax, style);
end

function draw_stream_panel(fig, position, stream, axis_limit, order, style)
layout = Test_Project_IQ_Demod_Layout();
gap = 0.010;
plot_width = position(3)*layout.constellation_fraction;
table_width = position(3)-plot_width-gap;
plot_ax = axes('Parent', fig, 'Units', 'normalized', ...
    'Position', [position(1) position(2) plot_width position(4)]);
table_ax = axes('Parent', fig, 'Units', 'normalized', ...
    'Position', [position(1)+plot_width+gap position(2) table_width position(4)]);
symbols = stream.constellation_symbols(:);
plot(plot_ax, real(symbols), imag(symbols), '.', ...
    'Color', style.Colors(1,:), 'MarkerSize', 2.5);
hold(plot_ax, 'on');
ideal = qammod((0:order-1).', order, 'UnitAveragePower', true);
plot(plot_ax, real(ideal), imag(ideal), 'ks', 'LineStyle', 'none', ...
    'MarkerSize', 5.5, 'LineWidth', 1.0);
hold(plot_ax, 'off');
axis(plot_ax, 'equal');
xlim(plot_ax, [-axis_limit axis_limit]);
ylim(plot_ax, [-axis_limit axis_limit]);
title(plot_ax, sprintf('%s 星座图', modulation_text(order)), 'FontWeight', 'bold');
xlabel(plot_ax, 'I');
ylabel(plot_ax, 'Q');
apply_style(plot_ax, style);
rows = {
    '状态', pass_text(stream.pass);
    '有效符号', sprintf('%d', stream.payload_symbol_count);
    'EVM', sprintf('%.2f %%', 100*stream.evm_rms);
    'MER', sprintf('%.2f dB', stream.mer_db);
    '译码前 BER', ber_text(stream.pre_fec_ber, stream.fec, 'pre_fec')};
if isfield(stream.fec, 'enabled') && stream.fec.enabled
    rows(end+1,:) = {'译码后 BER', ber_text(stream.post_fec_ber, stream.fec, 'post_fec')};
    rows(end+1,:) = {'LDPC 迭代', mat2str(stream.actual_iterations)};
else
    rows(end+1,:) = {'FEC', '未编码'};
end
draw_table(table_ax, '选中帧 · 解调指标', rows, style);
set(findall(table_ax, 'Type', 'text'), 'FontSize', 10);
end

function draw_table(ax, heading, rows, style)
axis(ax, [0 1 0 1]);
axis(ax, 'off');
rectangle(ax, 'Position', [0.01 0.01 0.98 0.98], ...
    'EdgeColor', [0.68 0.68 0.68], 'LineWidth', 0.8);
text(ax, 0.05, 0.955, heading, 'FontName', style.FontName, ...
    'FontSize', 8.5, 'FontWeight', 'bold', 'VerticalAlignment', 'top', ...
    'Interpreter', 'none');
y = linspace(0.84,0.07,size(rows,1));
for row = 1:size(rows,1)
    text(ax, 0.05, y(row), rows{row,1}, 'FontName', style.FontName, ...
        'FontSize', 6.8, 'Color', [0.18 0.18 0.18], 'Interpreter', 'none');
    text(ax, 0.95, y(row), rows{row,2}, 'FontName', style.FontName, ...
        'FontSize', 6.8, 'HorizontalAlignment', 'right', ...
        'FontWeight', 'bold', 'Interpreter', 'none');
end
end

function limit = shared_constellation_limit(streams, order)
ideal = qammod((0:order-1).', order, 'UnitAveragePower', true);
minimum = 1.25*max([abs(real(ideal));abs(imag(ideal))]);
values = [];
for stream = 1:numel(streams)
    symbols = streams(stream).constellation_symbols(:);
    values = [values; abs(real(symbols)); abs(imag(symbols))]; %#ok<AGROW>
end
values = sort(values(isfinite(values)));
if isempty(values)
    limit = minimum;
else
    index = max(1,ceil(0.995*numel(values)));
    limit = max(minimum,1.05*values(index));
end
limit = min(limit,2.0);
end

function index = display_index(count, maximum)
if count <= 0
    index = zeros(0,1);
    return;
end
shown = min(count, maximum);
index = unique(round(linspace(1,count,shown))).';
end

function apply_style(ax, style)
Test_Project_Apply_Axes_Style(ax, style);
set(ax, 'FontSize', 7.5);
end

function placeholder(ax, message, style)
axis(ax, 'off');
text(ax, 0.5, 0.5, message, 'HorizontalAlignment', 'center', ...
    'VerticalAlignment', 'middle', 'FontName', style.FontName, ...
    'FontSize', 8, 'Color', [0.55 0.10 0.10], 'Interpreter', 'none');
end

function text_value = compact_vector(value, format)
items = arrayfun(@(item) sprintf(format,item), value(:).', ...
    'UniformOutput', false);
text_value = ['[',strjoin(items,' '),']'];
end

function value = modulation_text(order)
if order == 4
    value = 'QPSK';
else
    value = sprintf('%dQAM', order);
end
end

function text_value = pass_text(value)
if logical(value)
    text_value = 'PASS';
else
    text_value = 'FAIL';
end
end

function value = reported_cfo(sync)
value = sync.coarse_cfo_hz;
if isfield(sync, 'total_cfo_hz')
    value = sync.total_cfo_hz;
end
end

function value = field_or(source, name, fallback)
if isstruct(source) && isfield(source, name) && ~isempty(source.(name))
    value = source.(name);
else
    value = fallback;
end
end

function close_figure(fig)
if isgraphics(fig, 'figure')
    close(fig);
end
end


function details=draw_complex_iq(target,raw,decoded,cfg,condition,show_window)
layout=Test_Project_IQ_Demod_Layout(); style=Test_Project_Plot_Style();
existing=isscalar(target) && isgraphics(target,'figure');
if existing
    fig=target;
    delete(findall(fig,'Type','axes'));
    delete(findall(fig,'Tag','complex_iq_header'));
    delete(findall(fig,'Tag','complex_iq_footer'));
else
    fig=figure('Visible','off','Units','pixels','Position',[30 30 layout.figure_size],'Color','w');
    if ~show_window, cleanup=onCleanup(@()close_figure(fig)); end
end
setappdata(fig,'complex_iq_template',layout.id);
label='I/Q 解调总览';
if isstruct(condition), label=field_or(condition,'display_title',field_or(condition,'condition_id',label)); end
kind='实测';
if isfield(raw,'simulation_options') || ...
        (isfield(raw,'synthetic') && raw.synthetic)
    kind='仿真';
end
annotation(fig,'textbox',layout.header,'String',sprintf('%s  %s    %s · %.3f GBd · ADC %.3g GSa/s', ...
    label,kind,modulation_text(cfg.waveform.modulation_order),cfg.waveform.symbol_rate_hz/1e9,raw.sample_rate_hz/1e9), ...
    'EdgeColor','none','FontName',style.FontName,'FontWeight','bold','Interpreter','none','Tag','complex_iq_header');
draw_raw_waveform(fig,layout.waveform,raw,decoded,cfg,style);
delete(findall(fig,'Tag','demod_raw_note')); title(gca,'原始 I/Q 波形');
draw_relative_psd(fig,layout.spectrum_full,raw,cfg,style);
fullax=gca; title(fullax,'完整复基带频谱'); xlim(fullax,[-1 1]*raw.sample_rate_hz/2e9);
zoomax=copyobj(fullax,fig); zoomax.Position=layout.spectrum_band;
title(zoomax,'信号带内放大');
edge=cfg.waveform.symbol_rate_hz*(1+cfg.waveform.rolloff)/2;
limit=min(edge,raw.sample_rate_hz/2)/1e9;
xlim(zoomax,[-limit limit]); ylim(zoomax,[-35 3]);
draw_baseband_preview(fig,layout.matched_iq,decoded,style); title(gca,'匹配滤波后 I/Q');
draw_sync_trace(fig,layout.synchronization,decoded,style);
delete(findall(fig,'Tag','demod_sync_note'));
sy=decoded.synchronization; correction='校正状态未保存';
if isfield(sy,'sro_applied')
    if sy.sro_applied, correction='已校正'; else, correction='未校正'; end
end
title(gca,{sprintf('帧同步 · 窗口内 %d 帧',sy.complete_frames), ...
    sprintf('CFO %.2f kHz · SRO %.3f ppm · %s',reported_cfo(sy)/1e3,sy.sro_ppm,correction)});
draw_equalizer_panel(fig,layout.training,decoded,style);
eq=decoded.primary_equalizer;
if isfield(eq,'training_timing_offset_samples')
    title(gca,{'均衡训练窗口搜索',sprintf('选中偏移 %+d sample · NMSE %.2f dB', ...
        eq.training_timing_offset_samples,10*log10(eq.training_nmse+eps))});
end
draw_pilot_tracking(fig,layout.tracking,decoded,style); title(gca,'导频相位与幅度跟踪');
lim=shared_constellation_limit(decoded.primary_streams,cfg.waveform.modulation_order);
draw_stream_panel(fig,layout.stream,decoded.primary_streams(1),lim,cfg.waveform.modulation_order,style);
annotation(fig,'textbox',layout.footer,'String','指标对应选中完整帧', ...
    'EdgeColor','none','FontName',style.FontName,'Interpreter','none','Tag','complex_iq_footer');
set(fig,'SizeChangedFcn',@(~,~)style_complex_iq(fig)); style_complex_iq(fig);
details=struct('template_id',layout.id,'panel_count',9,'stream_count',1, ...
    'constellation_axis_limit',lim,'resolution_dpi',style.ResolutionDPI, ...
    'source_kind',kind);
if ~existing
    Test_Project_Export_PNG(fig,target,style); details.output_path=target;
end
if existing || show_window, details.figure=fig; end
if show_window, set(fig,'Name','I/Q 解调总览','NumberTitle','off','Visible','on'); drawnow; end
end

function style_complex_iq(fig)
layout=Test_Project_IQ_Demod_Layout(); pos=getpixelposition(fig);
scale=min(1,max(.75,min(pos(3:4)./layout.figure_size)));
axs=findall(fig,'Type','axes');
for k=1:numel(axs)
    ax=axs(k); ax.FontSize=layout.axis_font*scale;
    ax.Title.FontSize=layout.title_font*scale; ax.Title.FontWeight='bold';
    lines=ax.Title.String;
    if iscell(lines) && numel(lines)>1
        for j=2:numel(lines)
            lines{j}=regexprep(lines{j},'^\\fontsize\{[^}]*\}\\rm ','');
            lines{j}=sprintf('\\fontsize{%g}\\rm %s',layout.note_font*scale,lines{j});
        end
        ax.Title.Interpreter='tex'; ax.Title.String=lines;
    end
end
texts=findall(fig,'Type','text');
for k=1:numel(texts)
    if isequal(texts(k).String,'选中帧 · 解调指标'), texts(k).FontSize=layout.title_font*scale; end
end
set(findall(fig,'Tag','complex_iq_header'),'FontSize',layout.header_font*scale);
set(findall(fig,'Tag','complex_iq_footer'),'FontSize',layout.note_font*scale);
end

function value=ber_text(ber,fec,prefix)
errors=field_or(fec,[prefix '_bit_error_count'],NaN);
bits=field_or(fec,[prefix '_bit_count'],NaN);
if isfinite(errors) && isfinite(bits)
    value=sprintf('%.4g  (%d/%d)',ber,errors,bits);
else
    value=sprintf('%.4g',ber);
end
end
