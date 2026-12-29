import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:sis_student_app/firebase_options.dart';
import 'package:sis_student_app/services/auth_service.dart';

import 'portal_app.dart';
import 'session/session_client.dart';

void main() {
  final refused = StreamController<SessionRefused>.broadcast();

  // Everything runs inside this, so every page's requests go through the one client.
  http.runWithClient(
    () => _start(refused.stream),
    () => SessionClient(http.Client(), refused.add),
  );
}

Future<void> _start(Stream<SessionRefused> refused) async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Office and lab computers are shared, so closing the tab must end the session.
  // SESSION survives a reload of the same tab, but not closing it.
  if (kIsWeb) {
    await FirebaseAuth.instance.setPersistence(Persistence.SESSION);
  }

  GetIt.instance.registerLazySingleton<AuthService>(() => AuthService());

  runApp(PortalApp(refused: refused));
}
