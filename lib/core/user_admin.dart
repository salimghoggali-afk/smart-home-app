import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

import 'user_access.dart';

/// Settings > Users (owner only, v2.2): the owner makes accounts for the
/// people of the home and chooses what each one gets.
///
/// Database:
///   users/{uid}: email, name, role "user", createdAt, createdBy, active
///   members/{uid}: true while the user has access
///   access/{uid}/{h}: what the user gets in home h (see [HomeGrant])
class UserAdmin {
  UserAdmin({FirebaseDatabase? db}) : _dbOverride = db;
  final FirebaseDatabase? _dbOverride;
  FirebaseDatabase get _db => _dbOverride ?? FirebaseDatabase.instance;

  /// The users made by the owner (and older members), live, by name.
  Stream<List<AppUser>> watchUsers(String ownerUid) {
    late final StreamController<List<AppUser>> out;
    final subs = <StreamSubscription<DatabaseEvent>>[];
    Object? users, members, access;
    var got = 0;
    void emit() {
      if (got < 3 || out.isClosed) return;
      final u = users is Map ? users as Map : const {};
      final m = members is Map ? members as Map : const {};
      final a = access is Map ? access as Map : const {};
      final ids = <String>{
        for (final e in u.entries)
          if (e.value is Map && (e.value as Map)['role'] == 'user') e.key.toString(),
        for (final e in m.entries)
          if (e.value == true) e.key.toString(),
      }..remove(ownerUid);
      final list = [
        for (final id in ids)
          AppUser(
            uid: id,
            email: ((u[id] as Map?)?['email'] ?? '').toString(),
            name: ((u[id] as Map?)?['name'] ?? '').toString(),
            active: m[id] == true,
            grants: AppUser.parseGrants(a[id]),
          ),
      ]..sort((x, y) {
          if (x.active != y.active) return x.active ? -1 : 1;
          return x.title.toLowerCase().compareTo(y.title.toLowerCase());
        });
      out.add(list);
    }

    void listen(String path, void Function(Object?) set) {
      var first = true;
      subs.add(_db.ref(path).onValue.listen((e) {
        set(e.snapshot.value);
        if (first) {
          first = false;
          got++;
        }
        emit();
      }, onError: out.addError));
    }

    out = StreamController<List<AppUser>>(
      onListen: () {
        listen('users', (v) => users = v);
        listen('members', (v) => members = v);
        listen('access', (v) => access = v);
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  /// Makes the user's account without signing the owner out: the account
  /// is made in a second, short-lived copy of Firebase on this phone.
  ///
  /// If the email already has an account (for example someone made it
  /// themselves earlier), [password] must be that account's password.
  /// Returns the new user's uid.
  Future<String> createUser({
    required String ownerUid,
    required String email,
    required String password,
    String name = '',
  }) async {
    final app = await Firebase.initializeApp(
      name: 'user-admin-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    String uid;
    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      UserCredential cred;
      try {
        cred = await auth.createUserWithEmailAndPassword(
            email: email.trim(), password: password);
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') rethrow;
        try {
          cred = await auth.signInWithEmailAndPassword(
              email: email.trim(), password: password);
        } on FirebaseAuthException catch (e2) {
          if (e2.code == 'wrong-password' || e2.code == 'invalid-credential') {
            throw const UserExistsException();
          }
          rethrow;
        }
      }
      uid = cred.user!.uid;
      try {
        await auth.signOut();
      } catch (_) {}
    } finally {
      try {
        await app.delete();
      } catch (_) {}
    }
    if (uid == ownerUid) throw const UserIsOwnerException();
    await _db.ref('users/$uid').update({
      'email': email.trim(),
      'name': name.trim(),
      'role': 'user',
      'createdAt': ServerValue.timestamp,
      'createdBy': ownerUid,
      'active': true,
    });
    await _db.ref('members/$uid').set(true);
    return uid;
  }

  Future<void> rename(String uid, String name) =>
      _db.ref('users/$uid/name').set(name.trim());

  /// Saves what the user gets in home [h]; nothing given removes the home.
  Future<void> setGrant(String uid, int h, HomeGrant grant) =>
      _db.ref('access/$uid/$h').set(grant.toJson());

  /// Takes away everything: the user can still sign in but sees no home.
  /// The account itself can only be deleted in the Firebase console.
  Future<void> removeAccess(String uid) async {
    await _db.ref('access/$uid').remove();
    await _db.ref('members/$uid').remove();
    await _db.ref('users/$uid/active').set(false);
  }

  /// Gives a removed user access again (with no home until the owner
  /// chooses).
  Future<void> restoreAccess(String uid) async {
    await _db.ref('members/$uid').set(true);
    await _db.ref('users/$uid/active').set(true);
  }

  Future<void> sendPasswordReset(String email) =>
      FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
}

class UserExistsException implements Exception {
  const UserExistsException();
}

class UserIsOwnerException implements Exception {
  const UserIsOwnerException();
}
