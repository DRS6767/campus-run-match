import 'run_session.dart';

/// 把一次跑步记录转成 GPX 1.1 文本（只导出本机已有的轨迹点，不补点）。
String buildRunGpx(RunSession session) {
  final name = escapeXml('跑步记录 ${session.id}');
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<gpx version="1.1" creator="campus-run-match" '
      'xmlns="http://www.topografix.com/GPX/1/1">',
    )
    ..writeln('  <metadata>')
    ..writeln('    <name>$name</name>')
    ..writeln('    <time>${_isoUtc(session.startedAt)}</time>')
    ..writeln('  </metadata>')
    ..writeln('  <trk>')
    ..writeln('    <name>$name</name>')
    ..writeln('    <type>running</type>')
    ..writeln('    <trkseg>');
  for (final point in session.points) {
    final lat = point.coordinate.lat.toStringAsFixed(6);
    final lon = point.coordinate.lon.toStringAsFixed(6);
    final time = DateTime.fromMillisecondsSinceEpoch(
      point.tMs,
      isUtc: true,
    ).toIso8601String();
    buffer
      ..writeln('      <trkpt lat="$lat" lon="$lon">')
      ..writeln('        <time>$time</time>')
      ..writeln('      </trkpt>');
  }
  buffer
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..write('</gpx>\n');
  return buffer.toString();
}

/// 导出文件名：只保留字母、数字、下划线和连字符，避免路径穿越或非法字符。
String gpxFileName(RunSession session) {
  final safe = session.id
      .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')
      .replaceAll(RegExp(r'_+'), '_');
  final trimmed = safe.length > 60 ? safe.substring(0, 60) : safe;
  final base = trimmed.isEmpty || trimmed == '_' ? 'run' : trimmed;
  return 'run_$base.gpx';
}

/// 转义 XML 文本与属性里的特殊字符。
String escapeXml(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _isoUtc(DateTime time) => time.toUtc().toIso8601String();
