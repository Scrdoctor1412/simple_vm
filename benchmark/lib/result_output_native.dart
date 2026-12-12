import 'dart:convert';
import 'dart:io';

class ResultOutput {
  ResultOutput(Map<String, String> settings) {
    final path = settings['output'];
    if (path == null) return;
    final file = File(path);
    file.parent.createSync(recursive: true);
    _sink = file.openWrite();
    record({
      'machine': {
        'os': Platform.operatingSystemVersion,
        'logicalCpus': Platform.numberOfProcessors,
        'dart': Platform.version,
      },
      'settings': {
        for (final entry in settings.entries)
          if (entry.key != 'output') entry.key: entry.value,
      },
    });
  }

  IOSink? _sink;

  void record(Map<String, Object> trial) => _sink?.writeln(jsonEncode(trial));

  Future<void> finish({required bool success}) async {
    final sink = _sink;
    if (sink == null) return;
    record({'completed': success});
    await sink.flush();
    await sink.close();
    exit(success ? 0 : 1);
  }
}
