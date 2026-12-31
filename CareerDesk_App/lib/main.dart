import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'widgets.dart';
import 'dashboard.dart';
import 'companies.dart';
import 'workspace.dart';
import 'profile.dart';
import 'data_transfer.dart';
import 'push.dart';

const url = String.fromEnvironment('VITE_SUPABASE_URL');
const key = String.fromEnvironment(
  'VITE_SUPABASE_PUBLISHABLE_KEY',
  defaultValue: String.fromEnvironment('VITE_SUPABASE_ANON_KEY'),
);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (url.isEmpty || key.isEmpty) {
    runApp(const SetupApp());
    return;
  }
  try {
    await Supabase.initialize(
      url: url,
      publishableKey: key,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        localStorage: const SecureSessionStorage(),
        authFlowType: AuthFlowType.implicit,
        detectSessionInUriPredicate: (uri) =>
            uri.scheme == 'careerdesk' &&
            uri.host == 'auth' &&
            uri.path == '/reset-password',
      ),
    );
    runApp(CareerDeskApp(api: Api(Supabase.instance.client)));
  } catch (e) {
    runApp(SetupApp(error: e.toString()));
  }
}

class SetupApp extends StatelessWidget {
  final String? error;
  const SetupApp({super.key, this.error});
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: careerTheme(),
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error ??
                  'Connect CareerDesk with the existing project environment.\n\nflutter run --dart-define-from-file=../.env',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}

class CareerDeskApp extends StatelessWidget {
  final Api api;
  const CareerDeskApp({super.key, required this.api});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CareerDesk',
    debugShowCheckedModeBanner: false,
    theme: careerTheme(),
    home: AuthGate(api: api),
  );
}

class AuthGate extends StatefulWidget {
  final Api api;
  const AuthGate({super.key, required this.api});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Session? session;
  bool recovery = false;
  StreamSubscription<AuthState>? subscription;
  @override
  void initState() {
    super.initState();
    session = widget.api.client.auth.currentSession;
    subscription = widget.api.client.auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        setState(() {
          session = state.session;
          if (state.event == AuthChangeEvent.passwordRecovery) recovery = true;
          if (state.event == AuthChangeEvent.signedOut) recovery = false;
        });
      },
      onError: (Object e) {
        if (mounted) message(context, e, error: true);
      },
    );
  }

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => session != null && !recovery
      ? Home(api: widget.api, key: ValueKey(session!.user.id))
      : Login(
          api: widget.api,
          recovery: recovery,
          onRecovered: () => setState(() => recovery = false),
        );
}

class Login extends StatefulWidget {
  final Api api;
  final bool recovery;
  final VoidCallback onRecovered;
  const Login({
    super.key,
    required this.api,
    required this.recovery,
    required this.onRecovered,
  });
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final account = TextEditingController(), password = TextEditingController();
  bool busy = false, hidden = true;
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    account.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      if (widget.recovery) {
        await widget.api.client.auth.updateUser(
          UserAttributes(password: password.text),
        );
        widget.onRecovered();
      } else {
        final id = account.text.trim();
        if (id.contains('@'))
          await widget.api.client.auth.signInWithPassword(
            email: id,
            password: password.text,
          );
        else {
          final mobile = id.replaceAll(RegExp(r'[\s()\-]'), '');
          if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(mobile))
            throw Exception('Enter a mobile number with country code.');
          await widget.api.client.auth.signInWithPassword(
            phone: mobile,
            password: password.text,
          );
        }
      }
    } catch (e) {
      if (mounted) message(context, e, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reset() async {
    final email = account.text.trim();
    if (!email.contains('@')) {
      message(context, 'Enter your login email first.', error: true);
      return;
    }
    try {
      await widget.api.client.auth.resetPasswordForEmail(
        email,
        redirectTo: 'careerdesk://auth/reset-password',
      );
      if (mounted)
        message(context, 'Open the password reset link sent to your email.');
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(22),
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset('assets/logo.png', width: 72, height: 72),
              ),
            ),
            const SizedBox(height: 16),
            const Center(
              child: Text(
                'careerdesk.',
                style: TextStyle(
                  color: green,
                  fontWeight: FontWeight.w700,
                  fontSize: 28,
                ),
              ),
            ),
            const SizedBox(height: 32),
            Panel(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.recovery
                          ? 'Choose a new password'
                          : 'Welcome back',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Manage your job search and projects on any device.',
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 24),
                    if (!widget.recovery) ...[
                      TextFormField(
                        controller: account,
                        decoration: const InputDecoration(
                          labelText: 'Email or mobile number',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        keyboardType: TextInputType.emailAddress,
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Enter your email or phone'
                            : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextFormField(
                      controller: password,
                      obscureText: hidden,
                      decoration: InputDecoration(
                        labelText: widget.recovery
                            ? 'New password'
                            : 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => hidden = !hidden),
                          icon: Icon(
                            hidden
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => v == null || v.isEmpty
                          ? 'Enter your password'
                          : widget.recovery && v.length < 8
                          ? 'Use at least eight characters'
                          : null,
                      onFieldSubmitted: (_) => submit(),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      child: busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              widget.recovery ? 'Update password' : 'Sign in',
                            ),
                    ),
                    if (!widget.recovery)
                      TextButton(
                        onPressed: busy ? null : reset,
                        child: const Text('Forgot password?'),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Center(
              child: Text(
                'Your private directory and workspace',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class Destination {
  final String key, label;
  final IconData icon;
  const Destination(this.key, this.label, this.icon);
}

const workspaceDestinations = [
  Destination('projects', 'Projects', Icons.dashboard_outlined),
  Destination('clients', 'Clients', Icons.groups_outlined),
  Destination('leads', 'Leads', Icons.contact_page_outlined),
  Destination('milestones', 'Milestones', Icons.checklist),
  Destination('tickets', 'Tickets', Icons.confirmation_number_outlined),
  Destination('requirements', 'Requirements', Icons.description_outlined),
  Destination('invoices', 'Invoices', Icons.receipt_long_outlined),
  Destination('earnings', 'Earnings', Icons.payments_outlined),
  Destination(
    'roles',
    'Roles & permissions',
    Icons.admin_panel_settings_outlined,
  ),
  Destination('preferences', 'Preferences', Icons.tune),
  Destination('users', 'Users', Icons.manage_accounts_outlined),
];
List<Destination> allowed(Access access) => [
  if (access.admin) ...[
    const Destination(
      'admin-companies',
      'Companies dashboard',
      Icons.space_dashboard_outlined,
    ),
    const Destination(
      'admin-projects',
      'Projects dashboard',
      Icons.dashboard_outlined,
    ),
    const Destination('companies', 'Companies', Icons.business_outlined),
    const Destination(
      'applications',
      'Applications',
      Icons.view_kanban_outlined,
    ),
    const Destination('contacts', 'Contacts', Icons.contacts_outlined),
    const Destination('references', 'References', Icons.bookmark_border),
    const Destination('data', 'Import / export', Icons.storage_outlined),
  ] else ...[
    if (access.employee)
      const Destination(
        'employee-dashboard',
        'Employee dashboard',
        Icons.space_dashboard_outlined,
      ),
    if (access.client)
      const Destination(
        'client-dashboard',
        'Client dashboard',
        Icons.dashboard_outlined,
      ),
  ],
  for (final item in workspaceDestinations)
    if (access.module(item.key)) item,
  const Destination('profile', 'My profile', Icons.person_outline),
];

class Home extends StatefulWidget {
  final Api api;
  const Home({super.key, required this.api});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  Access? access;
  List<Destination> destinations = [];
  String selected = '';
  Object? problem;
  int revision = 0, generation = 0;
  late final PushService push = PushService(widget.api);
  RealtimeChannel? live;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshAccess();
    push.initialize(
      refresh,
      notify: () {
        if (mounted) message(context, 'You have a new CareerDesk update.');
      },
    );
    live = widget.api.client
        .channel('mobile-${widget.api.userId}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'companies',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'created_by',
            value: widget.api.userId,
          ),
          callback: (_) => liveRefresh(),
        )
        .subscribe();
  }

  void liveRefresh() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 900), refresh);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    debounce?.cancel();
    push.dispose();
    if (live != null) widget.api.client.removeChannel(live!);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void refresh() {
    if (!mounted) return;
    refreshAccess();
    if (!['profile', 'data'].contains(selected)) setState(() => revision++);
  }

  Future<void> refreshAccess() async {
    final id = ++generation;
    try {
      final next = Access(await widget.api.access());
      final list = allowed(next);
      if (!mounted || id != generation) return;
      setState(() {
        access = next;
        destinations = list;
        problem = null;
        if (!list.any((d) => d.key == selected)) selected = list.first.key;
      });
    } catch (e) {
      if (mounted && id == generation)
        setState(() {
          problem = e;
          access = null;
          destinations = [];
        });
    }
  }

  void navigate(String target) {
    if (destinations.any((d) => d.key == target))
      setState(() => selected = target);
  }

  Future<void> signOut() async {
    await push.signOut();
    await widget.api.client.auth.signOut(scope: SignOutScope.local);
  }

  void more() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .78,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            children: [
              Text(
                'CareerDesk modules',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              for (final item in destinations)
                ListTile(
                  leading: Icon(item.icon, color: green),
                  title: Text(item.label),
                  selected: selected == item.key,
                  selectedTileColor: mint,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  onTap: () {
                    Navigator.pop(sheet);
                    navigate(item.key);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget screen() {
    final value = access!;
    final k = ValueKey('$selected-$revision');
    return switch (selected) {
      'admin-companies' => DashboardPage(
        key: k,
        api: widget.api,
        role: 'admin',
        companies: true,
        onNavigate: navigate,
      ),
      'admin-projects' => DashboardPage(
        key: k,
        api: widget.api,
        role: 'admin',
        onNavigate: navigate,
      ),
      'employee-dashboard' => DashboardPage(
        key: k,
        api: widget.api,
        role: 'employee',
        onNavigate: navigate,
      ),
      'client-dashboard' => DashboardPage(
        key: k,
        api: widget.api,
        role: 'client',
        onNavigate: navigate,
      ),
      'companies' ||
      'applications' ||
      'contacts' ||
      'references' => CompaniesPage(key: k, api: widget.api, mode: selected),
      'data' => DataPage(key: k, api: widget.api),
      'profile' => ProfilePage(
        key: k,
        api: widget.api,
        access: value,
        push: push,
        onSignOut: signOut,
      ),
      _ => WorkspacePage(
        key: k,
        api: widget.api,
        module: selected,
        onPermissionsChanged: refreshAccess,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (access == null)
      return Scaffold(
        appBar: AppBar(title: const Text('CareerDesk'),actions:[IconButton(onPressed:signOut,icon:const Icon(Icons.logout),tooltip:'Sign out')]),
        body: problem == null
            ? const Center(child: CircularProgressIndicator())
            : Failure(problem!, refreshAccess),
      );
    final tabs = destinations.where((d) => d.key != 'profile').take(3).toList();
    if (tabs.isEmpty) tabs.add(destinations.last);
    final index = tabs.indexWhere((d) => d.key == selected);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset('assets/logo.png', width: 32, height: 32),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                destinations.firstWhere((d) => d.key == selected).label,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => navigate('profile'),
            tooltip: 'My profile',
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: SafeArea(bottom: false, child: screen()),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index < 0 ? tabs.length : index,
        destinations: [
          for (final item in tabs)
            NavigationDestination(
              icon: Icon(item.icon),
              label: switch (item.key) {
                'admin-companies' => 'Overview',
                'admin-projects' => 'Projects',
                'employee-dashboard' || 'client-dashboard' => 'Home',
                _ => item.label,
              },
            ),
          const NavigationDestination(
            icon: Icon(Icons.more_horiz),
            label: 'More',
          ),
        ],
        onDestinationSelected: (i) =>
            i == tabs.length ? more() : navigate(tabs[i].key),
      ),
    );
  }
}
