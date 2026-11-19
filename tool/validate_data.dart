import 'dart:convert';
import 'dart:io';

import 'package:sakaysaan/domain/validation/data_validator.dart';

void main(List<String> args) {
  var dataDir = 'assets/data';
  var isRelease = false;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--release') {
      isRelease = true;
    } else if (arg == '--dir' && i + 1 < args.length) {
      dataDir = args[++i];
    } else if (!arg.startsWith('--')) {
      dataDir = arg;
    }
  }

  final directory = Directory(dataDir);
  if (!directory.existsSync()) {
    stderr.writeln('Error: Data directory "$dataDir" does not exist.');
    exit(1);
  }

  final parsedFiles = <String, dynamic>{};
  final parseErrors = <String>[];

  for (final fileName in DataValidator.requiredFiles) {
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    if (!file.existsSync()) {
      continue;
    }
    try {
      final contents = file.readAsStringSync();
      parsedFiles[fileName] = jsonDecode(contents);
    } on FormatException catch (e) {
      parseErrors.add('[$fileName]: invalid JSON (${e.message})');
    } on FileSystemException catch (e) {
      parseErrors.add('[$fileName]: could not read file (${e.message})');
    }
  }

  if (parseErrors.isNotEmpty) {
    stderr.writeln('Data validation failed with JSON parse errors:');
    for (final error in parseErrors) {
      stderr.writeln('  - $error');
    }
    exit(1);
  }

  final result = DataValidator.validateDataset(
    parsedFiles,
    isRelease: isRelease,
  );

  if (!result.isValid) {
    stderr.writeln(
      'Data validation failed with ${result.issues.length} issue(s) '
      '(release mode: $isRelease):',
    );
    for (final issue in result.issues) {
      stderr.writeln('  - $issue');
    }
    exit(1);
  }

  stdout.writeln(
    'Data validation passed (${DataValidator.requiredFiles.length} files, '
    'release mode: $isRelease).',
  );
}
