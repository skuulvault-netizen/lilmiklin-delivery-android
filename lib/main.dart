import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  runApp(const LilMiklinDeliveryApp());
}

class LilMiklinDeliveryApp extends StatelessWidget {
  const LilMiklinDeliveryApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'LilMiklin Delivery',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A6)),
          useMaterial3: true,
        ),
        home: supabaseUrl.isEmpty || supabaseAnonKey.isEmpty
            ? const SetupRequiredPage()
            : const AuthGate(),
      );
}

class SetupRequiredPage extends StatelessWidget {
  const SetupRequiredPage({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'LilMiklin Delivery\n\nBuild configuration is incomplete. Set SUPABASE_URL and SUPABASE_ANON_KEY as secure build variables.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, snapshot) =>
            Supabase.instance.client.auth.currentSession == null
                ? const StaffSignInPage()
                : const DeliveryDashboardPage(),
      );
}

class StaffSignInPage extends StatefulWidget {
  const StaffSignInPage({super.key});

  @override
  State<StaffSignInPage> createState() => _StaffSignInPageState();
}

class _StaffSignInPageState extends State<StaffSignInPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> signIn() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: email.text.trim(),
        password: password.text,
      );
    } on AuthException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'Sign-in failed. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 64, color: Color(0xFF2457A6)),
                    const SizedBox(height: 16),
                    const Text('LilMiklin Delivery', textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
                    const Text('Owner & Delivery Staff Portal', textAlign: TextAlign.center),
                    const SizedBox(height: 32),
                    TextField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Staff email', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: password,
                      obscureText: true,
                      onSubmitted: (_) => busy ? null : signIn(),
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: busy ? null : signIn,
                      child: Text(busy ? 'Signing in…' : 'Sign in'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'For authorized LilMiklin owner and delivery staff only. Customers do not sign in here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class DeliveryDashboardPage extends StatelessWidget {
  const DeliveryDashboardPage({super.key});

  Future<void> signOut() => Supabase.instance.client.auth.signOut();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('LilMiklin Delivery'),
          actions: [IconButton(onPressed: signOut, icon: const Icon(Icons.logout))],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            Text('Delivery overview', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
            SizedBox(height: 6),
            Text('Owner and delivery staff workspace'),
            SizedBox(height: 20),
            _ModuleTile(Icons.assignment_outlined, 'Delivery assignments', 'View and allocate deliveries'),
            _ModuleTile(Icons.local_shipping_outlined, 'Delivery status', 'Update pickup, transit and delivery progress'),
            _ModuleTile(Icons.qr_code_scanner, 'QR verification', 'Verify orders at pickup and handover'),
            _ModuleTile(Icons.map_outlined, 'Routes & addresses', 'Open customer destinations in maps'),
            _ModuleTile(Icons.people_outline, 'Delivery staff', 'Manage workers and activity'),
            _ModuleTile(Icons.history, 'Delivery history', 'Review completed and failed deliveries'),
            SizedBox(height: 16),
            Text('Modules will be connected after verifying the existing database structure and access policies.',
                style: TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
      );
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile(this.icon, this.title, this.subtitle);
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(icon, color: const Color(0xFF2457A6)),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
        ),
      );
}
