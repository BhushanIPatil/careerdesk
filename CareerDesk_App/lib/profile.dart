import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
import 'push.dart';
import 'widgets.dart';

class ProfilePage extends StatefulWidget {
  final Api api;
  final Access access;
  final PushService push;
  final Future<void> Function() onSignOut;
  const ProfilePage({
    super.key,
    required this.api,
    required this.access,
    required this.push,
    required this.onSignOut,
  });
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Record profile = {};
  bool loading = true, busy = false, remove = false, pushEnabled = false;
  Object? error;
  final name = TextEditingController(), phone = TextEditingController();
  Uint8List? image;
  String extension = 'jpg';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final result = await widget.api.profile();
      final enabled = await widget.push.enabled();
      if (mounted)
        setState(() {
          profile = result;
          name.text = str(result['display_name']);
          phone.text = str(result['phone']);
          pushEnabled = enabled;
          loading = false;
          error = null;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          error = e;
        });
    }
  }

  Future<void> photo(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );
      if (picked == null) return;
      final data = await picked.readAsBytes();
      if (data.length > 5 * 1024 * 1024)
        throw Exception('Choose a JPEG, PNG or WebP picture under 5 MB.');
      final suffix = picked.name.split('.').last.toLowerCase();
      if (!['jpg', 'jpeg', 'png', 'webp'].contains(suffix))
        throw Exception('Choose JPEG, PNG or WebP.');
      if (mounted)
        setState(() {
          image = data;
          extension = suffix == 'jpeg' ? 'jpg' : suffix;
          remove = false;
        });
    } catch (e) {
      if (mounted) message(context, e, error: true);
    }
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      message(context, 'Enter a display name.', error: true);
      return;
    }
    setState(() => busy = true);
    try {
      final result = await widget.api.saveProfile(
        profile,
        name.text,
        phone.text,
        photo: image,
        extension: extension,
        remove: remove,
      );
      if (mounted)
        setState(() {
          profile = result;
          image = null;
          remove = false;
        });
      if (mounted) message(context, 'Profile saved.');
    } catch (e) {
      if (mounted) message(context, e, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> password() async {
    await openEditor(
      context,
      'Change password',
      {},
      (_) => [
        const FieldSpec(
          'current',
          'Current password',
          type: 'currentPassword',
          required: true,
        ),
        const FieldSpec(
          'password',
          'New password',
          type: 'password',
          required: true,
        ),
      ],
      (r) async {
        final user = widget.api.client.auth.currentUser!;
        await widget.api.client.auth.signInWithPassword(
          email: user.email?.isNotEmpty == true ? user.email : null,
          phone: user.email?.isNotEmpty == true ? null : user.phone,
          password: str(r['current']),
        );
        await widget.api.client.auth.updateUser(
          UserAttributes(password: str(r['password'])),
        );
      },
    );
  }

  Future<void> toggle(bool value) async {
    setState(() => busy = true);
    try {
      if (value)
        await widget.push.register();
      else
        await widget.push.disable();
      if (mounted) setState(() => pushEnabled = value);
      if (mounted)
        message(
          context,
          value ? 'Notifications enabled.' : 'Notifications disabled.',
        );
    } catch (e) {
      if (mounted) message(context, e, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return Failure(error!, load);
    final ImageProvider<Object>? avatar = remove
        ? null
        : image != null
        ? MemoryImage(image!)
        : str(profile['avatarUrl']).isNotEmpty
        ? NetworkImage(str(profile['avatarUrl']))
        : null;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: CircleAvatar(
                  radius: 46,
                  backgroundColor: mint,
                  backgroundImage: avatar,
                  child: avatar == null
                      ? const Icon(Icons.person_outline, size: 46, color: green)
                      : null,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: busy ? null : () => photo(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Camera'),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : () => photo(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Gallery'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            remove = true;
                            image = null;
                          }),
                    child: const Text('Remove'),
                  ),
                ],
              ),
              TextField(
                controller: name,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phone,
                enabled: !busy,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Contact phone'),
              ),
              Info('Login email', profile['email']),
              Info('Login mobile', widget.api.client.auth.currentUser?.phone),
              Info(
                'Assigned roles',
                records(
                  widget.access.data['assignedRoles'],
                ).map((r) => r['name']).join(', '),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy ? null : save,
                icon: const Icon(Icons.check),
                label: Text(busy ? 'Saving…' : 'Save profile'),
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Push notifications'),
                subtitle: const Text(
                  'Receive CareerDesk updates on this device',
                ),
                value: pushEnabled,
                onChanged: busy ? null : toggle,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: const Text('Change password'),
                onTap: busy ? null : password,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.red),
                title: const Text('Sign out'),
                onTap: busy ? null : widget.onSignOut,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
