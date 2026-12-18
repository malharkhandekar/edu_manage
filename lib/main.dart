import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'firebase_options.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/role_gate.dart';
import 'local/hive_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const useEmulator = bool.fromEnvironment('ERP_EMULATOR');
  await Firebase.initializeApp(
    options: useEmulator
        ? const FirebaseOptions(
            apiKey: 'demo-api-key',
            appId: '1:1234567890:web:1234567890abcdef',
            messagingSenderId: '1234567890',
            projectId: 'demo-edumanage',
            authDomain: 'demo-edumanage.firebaseapp.com',
          )
        : DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
  );

  // All three services use a demo project and localhost when selected.
  // Never mix a local Functions emulator with live Auth or Firestore.
  if (useEmulator) {
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
    FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8080);
    FirebaseFunctions.instanceFor(region: 'asia-south1')
        .useFunctionsEmulator('localhost', 5001);
  }

  await Hive.initFlutter();

  FirebaseAuth.instance.authStateChanges().listen((user) {
    HiveService.accountChanged(user?.uid);
  });

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool isDarkMode = false;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        isDarkMode = prefs.getBool('darkMode') ?? false;
      });
    }
  }

  Future<void> _changeTheme(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('darkMode', value);
    if (mounted) {
      setState(() {
        isDarkMode = value;
      });
    }
  }

  // ── Light theme matching your app's color system ──────────
  ThemeData get _lightTheme => ThemeData(
    brightness: Brightness.light,
    useMaterial3: false,
    scaffoldBackgroundColor: const Color(0xFFF7F7FB),
    colorScheme: const ColorScheme.light(
      primary: Color(0xFF6C63FF),
      secondary: Color(0xFF6C63FF),
      background: Color(0xFFF7F7FB),
      surface: Colors.white,
    ),
    cardColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFF7F7FB),
      foregroundColor: Color(0xFF1A1A2E),
      elevation: 0,
    ),
    textTheme: const TextTheme(
      bodyMedium: TextStyle(color: Color(0xFF1A1A2E)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: MaterialStateProperty.resolveWith((states) =>
      states.contains(MaterialState.selected)
          ? const Color(0xFF6C63FF)
          : Colors.white),
      trackColor: MaterialStateProperty.resolveWith((states) =>
      states.contains(MaterialState.selected)
          ? const Color(0xFF6C63FF).withOpacity(0.4)
          : Colors.grey.withOpacity(0.3)),
    ),
    dividerColor: const Color(0xFF6C63FF).withOpacity(0.10),
    fontFamily: 'Roboto',
  );

  // ── Dark theme matching your app's color system ───────────
  ThemeData get _darkTheme => ThemeData(
    brightness: Brightness.dark,
    useMaterial3: false,
    scaffoldBackgroundColor: const Color(0xFF0F0F1A),
    colorScheme: const ColorScheme.dark(
      primary: Color(0xFF6C63FF),
      secondary: Color(0xFF6C63FF),
      background: Color(0xFF0F0F1A),
      surface: Color(0xFF1C1C2E),
    ),
    cardColor: const Color(0xFF1C1C2E),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF0F0F1A),
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    textTheme: const TextTheme(
      bodyMedium: TextStyle(color: Colors.white),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: MaterialStateProperty.resolveWith((states) =>
      states.contains(MaterialState.selected)
          ? const Color(0xFF6C63FF)
          : Colors.white70),
      trackColor: MaterialStateProperty.resolveWith((states) =>
      states.contains(MaterialState.selected)
          ? const Color(0xFF6C63FF).withOpacity(0.4)
          : Colors.white.withOpacity(0.2)),
    ),
    dividerColor: Colors.white.withOpacity(0.07),
    fontFamily: 'Roboto',
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: AuthWrapper(onThemeChanged: _changeTheme),
    );
  }
}

class AuthWrapper extends StatelessWidget {
  final Function(bool) onThemeChanged;

  const AuthWrapper({super.key, required this.onThemeChanged});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasData && snapshot.data != null) {
          return RoleGate(
            key: ValueKey(snapshot.data!.uid),
            user: snapshot.data!,
            onThemeChanged: onThemeChanged,
          );
        }

        return const LoginScreen();
      },
    );
  }
}
