import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:plugin_runtime/plugin_runtime.dart';

// The app refuses to execute an entry larger than this D4rt source limit.
const int _maxEntryBytes = 256 * 1024;

// The app reads signature.json with this exact ceiling.
const int _maxSignatureBytes = 4 * 1024;

const String _privateKeyFileName = 'plugin_signing_key.seed';
const String _publicKeyFileName = 'plugin_signing_key.pub';

/// Runs the interactive Shinga plugin signing tool.
Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    _out('Usage: dart tools/sign_plugin.dart');
    exitCode = 64;
    return;
  }

  _out('Shinga plugin signing tool');
  _out('');

  while (true) {
    _out('1) Inspect plugin');
    _out('2) Generate key pair');
    _out('3) Sign plugin');
    _out('4) Quit');
    stdout.write('Select [1-4]: ');
    final input = stdin.readLineSync();
    if (input == null) {
      _out('');
      return;
    }
    switch (input.trim()) {
      case '1':
        await _run(_inspectPlugin);
      case '2':
        await _run(_generateKeyPair);
      case '3':
        await _run(_signPlugin);
      case '4':
      case 'q':
      case 'Q':
        _out('Bye.');
        return;
      default:
        _out('Unknown option. Enter 1, 2, 3, or 4.');
        _out('');
    }
  }
}

Future<void> _inspectPlugin() async {
  final path = _promptPath('Plugin folder: ');
  final directory = Directory(path).absolute;
  final plugin = await _loadPlugin(directory);
  _printPluginInfo(plugin.manifest);
  _out('');

  final List<int>? signatureBytes;
  try {
    signatureBytes = await _readSignature(plugin.reader);
  } on PluginPackageReadException catch (error) {
    _out('Signature: Invalid signature');
    _out('Reason: ${_describeReadError(error)}');
    return;
  }
  if (signatureBytes == null) {
    _out('Signature: Unsigned local project');
    return;
  }

  final verification = await const PluginSigningService().verify(
    manifestBytes: plugin.manifestBytes,
    entryPath: plugin.manifest.entry.value,
    entryBytes: plugin.entryBytes,
    signatureBytes: signatureBytes,
    trustedKeys: productionTrustedPluginKeys,
  );
  _printVerification(verification);
}

Future<void> _generateKeyPair() async {
  final path = _promptPath('Folder for the key pair: ');
  final directory = Directory(path).absolute;
  if (!directory.existsSync()) {
    directory.createSync(recursive: true);
    await _restrictPermissions(directory.path, '700');
  }

  final privateFile = File(_childPath(directory.path, _privateKeyFileName));
  final publicFile = File(_childPath(directory.path, _publicKeyFileName));
  for (final file in [privateFile, publicFile]) {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound && type != FileSystemEntityType.file) {
      throw _ToolError('${file.path} exists but is not a regular file.');
    }
  }
  if (privateFile.existsSync() || publicFile.existsSync()) {
    if (!_confirm('Key files already exist in ${directory.path}. Overwrite? [y/N]: ')) {
      _out('Key generation cancelled.');
      return;
    }
  }

  final pair = await const PluginSigningService().generateKeyPair();
  try {
    privateFile.writeAsBytesSync(pair.privateKeySeed, flush: true);
    publicFile.writeAsStringSync('${pair.publicKey}\n', flush: true);
  } finally {
    _zero(pair.privateKeySeed);
  }
  await _restrictPermissions(privateFile.path, '600');

  _out('Private key: ${privateFile.path}');
  _out('Public key:  ${publicFile.path}');
  _out('Public key value: ${pair.publicKey}');
  _out('');
  _out('Keep the private key secret and never commit it.');
  _out('To trust this key, add the public key to shingaDeveloperPublicKeys or');
  _out(
    'trustedPublisherPublicKeys in packages/plugin_runtime/lib/src/package/signing/trusted_plugin_keys.dart',
  );
}

Future<void> _signPlugin() async {
  final path = _promptPath('Plugin folder: ');
  final directory = Directory(path).absolute;
  final plugin = await _loadPlugin(directory);
  _printPluginInfo(plugin.manifest);
  _out('');

  final signatureFile = File(_childPath(directory.path, 'signature.json'));
  final signatureType = FileSystemEntity.typeSync(
    signatureFile.path,
    followLinks: false,
  );
  if (signatureType != FileSystemEntityType.notFound) {
    if (signatureType != FileSystemEntityType.file) {
      throw const _ToolError('signature.json exists but is not a regular file.');
    }
    if (!_confirm('signature.json already exists. Overwrite? [y/N]: ')) {
      _out('Signing cancelled.');
      return;
    }
  }

  final keyPath = _promptPath('Private key file: ');
  final seed = _readPrivateSeed(keyPath);
  try {
    final signature = await const PluginSigningService().sign(
      privateKeySeed: seed,
      manifestBytes: plugin.manifestBytes,
      entryPath: plugin.manifest.entry.value,
      entryBytes: plugin.entryBytes,
    );
    final signatureBytes = signature.toBytes();
    signatureFile.writeAsBytesSync(signatureBytes, flush: true);

    _out('Signed: ${signatureFile.path}');
    _out('Public key: ${_encodeBinary(signature.publicKey)}');
    _out('Key fingerprint: ${signature.keyFingerprint}');
    _out('Content digest: ${_encodeBinary(signature.digest)}');
    _out('');

    final verification = await const PluginSigningService().verify(
      manifestBytes: plugin.manifestBytes,
      entryPath: plugin.manifest.entry.value,
      entryBytes: plugin.entryBytes,
      signatureBytes: signatureBytes,
      trustedKeys: productionTrustedPluginKeys,
    );
    _printVerification(verification);
    if (verification.status == PluginSignerStatus.unknownSigned) {
      _out('');
      _out('This public key is not in the app trust registry, so the app will show');
      _out('"Unknown signed publisher". Add it to trusted_plugin_keys.dart to change that.');
    }
  } finally {
    _zero(seed);
  }
}

Future<_LoadedPlugin> _loadPlugin(Directory directory) async {
  if (!directory.existsSync()) {
    throw _ToolError('Plugin folder not found: ${directory.path}');
  }

  final reader = DirectoryPluginPackageReader(directory);
  final List<int> manifestBytes;
  try {
    manifestBytes = await reader.readBytes(
      pluginManifestPath,
      maxBytes: PluginManifestLoader.defaultMaxManifestBytes,
    );
  } on PluginPackageReadException catch (error) {
    if (error.failure == PluginPackageReadFailure.notFound) {
      throw _ToolError('manifest.json not found in ${directory.path}');
    }
    rethrow;
  }

  final loaded = const PluginManifestLoader(
    parser: PluginManifestParser(),
  ).decode(manifestBytes);
  if (loaded is! ManifestLoadSuccess) {
    final details = loaded.diagnostics
        .map((diagnostic) => '  ${diagnostic.code}: ${diagnostic.message}')
        .join('\n');
    throw _ToolError('manifest.json is invalid:\n$details');
  }
  final manifest = loaded.manifest;
  if (!manifest.pluginApiVersion.accepts()) {
    throw _ToolError(
      'Plugin environment requirement ${manifest.pluginApiVersion.value} '
      'does not accept ${PluginApiVersion.environment}.',
    );
  }

  final List<int> entryBytes;
  try {
    entryBytes = await reader.readBytes(
      manifest.entry.value,
      maxBytes: _maxEntryBytes,
    );
  } on PluginPackageReadException catch (error) {
    if (error.failure == PluginPackageReadFailure.notFound) {
      throw _ToolError(
        'Entry file "${manifest.entry.value}" not found in ${directory.path}',
      );
    }
    rethrow;
  }

  return _LoadedPlugin(
    reader: reader,
    manifestBytes: manifestBytes,
    manifest: manifest,
    entryBytes: entryBytes,
  );
}

Future<List<int>?> _readSignature(DirectoryPluginPackageReader reader) async {
  try {
    return await reader.readBytes(
      'signature.json',
      maxBytes: _maxSignatureBytes,
    );
  } on PluginPackageReadException catch (error) {
    if (error.failure == PluginPackageReadFailure.notFound) return null;
    rethrow;
  }
}

Uint8List _readPrivateSeed(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw _ToolError('Private key file not found: ${file.absolute.path}');
  }
  final bytes = file.readAsBytesSync();
  if (bytes.length != 32) {
    throw _ToolError(
      'Private key must be exactly 32 raw bytes; found ${bytes.length}. '
      'Use the .seed file created by this tool.',
    );
  }
  return bytes;
}

void _printPluginInfo(PluginManifest manifest) {
  _out('Plugin: ${manifest.name}');
  _out('ID: ${manifest.id.value}');
  _out('Version: ${manifest.version.value}');
  _out('Entry: ${manifest.entry.value}');
}

void _printVerification(PluginSignatureVerification verification) {
  _out('Signature: ${_signerLabel(verification.status)}');
  switch (verification) {
    case PluginAuthenticatedSignature():
      _out('Public key: ${verification.publicKey}');
      _out('Key fingerprint: ${verification.keyFingerprint}');
      _out('Content digest: ${verification.digest}');
    case PluginInvalidSignature():
      _out('Reason: ${_diagnosticLabel(verification.diagnostic)}');
    case PluginUnsignedSignature():
      return;
  }
}

String _signerLabel(PluginSignerStatus status) => switch (status) {
  PluginSignerStatus.shingaDeveloper => 'Shinga developer',
  PluginSignerStatus.trustedPublisher => 'Trusted publisher',
  PluginSignerStatus.unknownSigned => 'Unknown signed publisher',
  PluginSignerStatus.unsigned => 'Unsigned local project',
  PluginSignerStatus.invalid => 'Invalid signature',
};

String _diagnosticLabel(PluginSignatureDiagnostic diagnostic) => switch (diagnostic) {
  PluginSignatureDiagnostic.invalidManifest => 'invalid manifest',
  PluginSignatureDiagnostic.invalidEntryPath => 'invalid or mismatched entry path',
  PluginSignatureDiagnostic.malformedSignature => 'malformed signature.json',
  PluginSignatureDiagnostic.digestMismatch => 'content digest mismatch',
  PluginSignatureDiagnostic.signatureMismatch => 'Ed25519 signature mismatch',
};

String _describeReadError(PluginPackageReadException error) {
  final path = error.relativePath;
  final limit = error.maxBytes;
  return switch (error.failure) {
    PluginPackageReadFailure.invalidPath => 'Invalid package path "$path".',
    PluginPackageReadFailure.notFound => '"$path" was not found.',
    PluginPackageReadFailure.notFile => '"$path" is not a regular file.',
    PluginPackageReadFailure.tooLarge =>
      limit == null ? '"$path" exceeds the size limit.' : '"$path" exceeds the $limit byte limit.',
    PluginPackageReadFailure.outsidePackage => '"$path" is outside the plugin folder.',
    PluginPackageReadFailure.symbolicLink => '"$path" must not be a symbolic link.',
    PluginPackageReadFailure.changedDuringRead => '"$path" changed while being read.',
    PluginPackageReadFailure.pathCaseMismatch => '"$path" does not match the on-disk casing.',
    PluginPackageReadFailure.io => '"$path" could not be read.',
  };
}

Future<void> _run(Future<void> Function() action) async {
  try {
    await action();
  } on _ToolError catch (error) {
    _out('Error: ${error.message}');
  } on PluginPackageReadException catch (error) {
    _out('Error: ${_describeReadError(error)}');
  } on FileSystemException catch (error) {
    final path = error.path;
    _out('Error: ${error.message}${path == null ? '' : ' ($path)'}');
  } on FormatException catch (error) {
    _out('Error: ${error.message}');
  } on Exception catch (error) {
    _out('Error: $error');
  }
  _out('');
  stdout.write('Press Enter to return to the menu...');
  stdin.readLineSync();
  _out('');
}

String _promptPath(String label) {
  stdout.write(label);
  final input = stdin.readLineSync();
  if (input == null) throw const _ToolError('Input closed.');
  var value = input.trim();
  if (value.length >= 2) {
    final first = value[0];
    final last = value[value.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      value = value.substring(1, value.length - 1).trim();
    }
  }
  if (value.isEmpty) throw const _ToolError('Path cannot be empty.');
  return _expandHome(value);
}

String _expandHome(String path) {
  if (path != '~' && !path.startsWith('~/') && !path.startsWith(r'~\')) {
    return path;
  }
  final home = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  if (home == null || home.isEmpty) return path;
  return path == '~' ? home : '$home${path.substring(1)}';
}

bool _confirm(String prompt) {
  stdout.write(prompt);
  final input = stdin.readLineSync();
  if (input == null) return false;
  final value = input.trim().toLowerCase();
  return value == 'y' || value == 'yes';
}

Future<void> _restrictPermissions(String path, String mode) async {
  if (Platform.isWindows) return;
  try {
    await Process.run('chmod', [mode, path]);
  } on ProcessException {
    // Permissions are best effort; the key remains usable.
    return;
  }
}

String _encodeBinary(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

String _childPath(String directory, String name) {
  final separator = Platform.pathSeparator;
  final normalized = directory.replaceAll(RegExp(r'[\\/]'), separator);
  final trimmed = normalized.replaceAll(RegExp(r'[\\/]+$'), '');
  return '$trimmed$separator$name';
}

void _zero(Uint8List bytes) => bytes.fillRange(0, bytes.length, 0);

void _out(Object? value) => stdout.writeln(value);

final class _LoadedPlugin {
  const _LoadedPlugin({
    required this.reader,
    required this.manifestBytes,
    required this.manifest,
    required this.entryBytes,
  });

  final DirectoryPluginPackageReader reader;
  final List<int> manifestBytes;
  final PluginManifest manifest;
  final List<int> entryBytes;
}

final class _ToolError implements Exception {
  const _ToolError(this.message);

  final String message;
}
