import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sis_student_app/firebase_options.dart';
import 'package:sis_student_app/services/auth_service.dart';

import 'portal_app.dart';

void main() async {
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

  runApp(const PortalApp());
}
