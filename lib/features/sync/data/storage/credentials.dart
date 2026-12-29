import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:shinga/features/sync/data/storage/custody_database.dart';
import 'package:shinga_cloud/shinga_cloud.dart';
import 'package:shinga_pki/shinga_pki.dart';

/// Authenticated role-separated slots owned by one exclusive installation.
final class SyncCredentials implements MemberVault {
  SyncCredentials._(this._dao, this._id, this._root);

  final CustodyDao _dao;
  final String _id;
  final SecretKey _root;
  static final _aead = AesGcm.with256bits();
  static final _derive = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static const _slots = ['witness', 'member', 'endpoint', 'attempt'];

  /// Verifies the authenticated installation witness, including outside membership.
  /// Only the exclusive creator may initialize an empty database.
  static Future<SyncCredentials> open(
    CustodyDao dao,
    String id,
    SecretKey root, {
    required bool fresh,
  }) async {
    final owner = SyncCredentials._(dao, id, root);
    if (fresh) {
      await dao.initialize([
        for (final slot in _slots)
          await owner._seal(slot, 1, slot == 'witness' ? ascii.encode(id) : Uint8List(0)),
      ]);
    }
    if (ascii.decode((await owner._read('witness')).bytes) != id) throw TrustFailure.identity;
    return owner;
  }

  Future<SecretKey> _key(String slot) => _derive.deriveKey(
    secretKey: _root,
    nonce: ascii.encode(_id),
    info: ascii.encode('shinga/sync/v1/$slot'),
  );

  List<int> _binding(String slot, int generation) => ascii.encode('v1:$_id:$slot:$generation');

  Future<SealedRecord> _seal(String slot, int generation, List<int> bytes) async {
    final sealed = await _aead.encrypt(
      bytes,
      secretKey: await _key(slot),
      aad: _binding(slot, generation),
    );
    return SealedRecord(slot: slot, generation: generation, payload: sealed.concatenation());
  }

  Future<({int generation, Uint8List bytes})> _read(String slot) async {
    final row = await _dao.record(slot);
    if (row.payload.length < 28 || row.payload.length > 65536 || row.generation < 1) {
      throw TrustFailure.identity;
    }
    final box = SecretBox.fromConcatenation(row.payload, nonceLength: 12, macLength: 16);
    try {
      final bytes = await _aead.decrypt(
        box,
        secretKey: await _key(slot),
        aad: _binding(slot, row.generation),
      );
      return (
        generation: row.generation,
        bytes: bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
      );
    } on SecretBoxAuthenticationError {
      throw TrustFailure.identity;
    }
  }

  Future<void> _replace(String slot, int generation, List<int> bytes) async {
    await _dao.publish(await _seal(slot, generation + 1, bytes));
  }

  @override
  Future<Uint8List?> read() async {
    final seed = (await _read('member')).bytes;
    if (seed.isEmpty) return null;
    if (seed.length != 32) throw TrustFailure.identity;
    return seed;
  }

  @override
  Future<void> create(Uint8List seed) async {
    final old = await _read('member');
    if (old.bytes.isNotEmpty || seed.length != 32) throw TrustFailure.identity;
    await _replace('member', old.generation, seed);
  }

  @override
  Future<void> erase() async {
    final old = await _read('member');
    if (old.bytes.isNotEmpty) await _replace('member', old.generation, const []);
  }

  /// Persist the exact selected trust path before creating a signed application.
  Future<void> remember(GroupInvitation? invitation) async {
    final prior = await _read('attempt');
    final link = invitation == null
        ? ''
        : invitation.nearby
        ? invitation.advertisement
        : invitation.link;
    if (link.isEmpty && prior.bytes.isEmpty) return;
    await _replace('attempt', prior.generation, ascii.encode(link));
  }

  /// Called only when the operational journal confirms a pending request.
  Future<GroupInvitation> recover() async {
    final link = ascii.decode((await _read('attempt')).bytes);
    return link.startsWith('shinga:lan:')
        ? GroupInvitation.nearby(link)
        : GroupInvitation.verified(link);
  }

  /// Loads a complete generation; authenticated absence is only valid on setup.
  Future<SyncEndpoint> endpoint() async {
    final row = await _read('endpoint');
    PrivateEndpoint? current;
    if (row.bytes.isNotEmpty) {
      final Object? data = jsonDecode(utf8.decode(row.bytes));
      if (data case [
        final String name,
        final String anchor,
        final String signer,
        final String leaf,
        final String key,
      ]) {
        try {
          current = PrivateEndpoint.restore(
            name: name,
            anchor: anchor,
            signingKey: signer,
            leaf: leaf,
            privateKey: key,
          );
        } on IssuanceFailure {
          throw TrustFailure.identity;
        }
      } else {
        throw TrustFailure.identity;
      }
    }
    return SyncEndpoint._(this, row.generation, current);
  }
}

/// Holds candidate material until the cloud TLS handshake authorizes publication.
final class SyncEndpoint implements EndpointVault {
  SyncEndpoint._(this._owner, this._generation, this._current);

  final SyncCredentials _owner;
  int _generation;
  PrivateEndpoint? _current;
  ({PrivateEndpoint record, EndpointCertificate material})? _candidate;

  /// Only true for the authenticated empty setup slot.
  bool get empty => _current == null;

  EndpointCertificate _material(PrivateEndpoint p) => EndpointCertificate(
    EndpointTrust.private(p.name, p.anchor),
    ascii.encode(p.leaf),
    ascii.encode(p.privateKey),
  );

  @override
  Future<EndpointCertificate> read() async {
    final p = _current ?? (throw TrustFailure.endpoint);
    final certificate = _material(p);
    if (!p.expires.isAfter(DateTime.now())) throw ExpiredEndpoint(certificate.trust, p.expires);
    return certificate;
  }

  @override
  Future<EndpointCertificate> issue(EndpointTrust? previous) async {
    final current = _current;
    if (previous?.anchor != current?.anchor || previous?.name != current?.name) {
      throw TrustFailure.endpoint;
    }
    try {
      final p = current == null ? PrivateEndpoint.create('sync.invalid') : current.renew();
      final certificate = _material(p);
      _candidate = (record: p, material: certificate);
      return certificate;
    } on IssuanceFailure {
      throw TrustFailure.endpoint;
    }
  }

  @override
  Future<void> save(EndpointCertificate certificate) async {
    final staged = _candidate;
    if (staged == null || !identical(staged.material, certificate)) throw TrustFailure.endpoint;
    final p = staged.record;
    await _owner._replace(
      'endpoint',
      _generation,
      utf8.encode(jsonEncode([p.name, p.anchor, p.signingKey, p.leaf, p.privateKey])),
    );
    _generation++;
    _current = p;
    _candidate = null;
  }
}
