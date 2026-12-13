import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/storage/hive_setup.dart';
import 'core/theme/app_theme.dart';
import 'core/config/storage_mode.dart';
import 'features/auth/ui/auth_gate.dart';
import 'core/storage/autofill_cache_service.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/vault/providers/vault_provider.dart';
import 'core/sync/sync_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Hive (must be first — config is stored here)
  await HiveSetup.init();
  
  // Load environment variables (may contain Supabase credentials)
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {
    // .env file may not exist in local-only mode — that's fine
  }

  // Only initialize Supabase if the user has chosen cloud sync mode
  final modeConfig = StorageModeConfig.load();
  if (modeConfig == null || modeConfig.isCloud) {
    final supabaseUrl = dotenv.env['SUPABASE_URL'] ?? '';
    final supabaseKey = dotenv.env['SUPABASE_ANON_KEY'] ?? '';
    if (supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty) {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabaseKey,
      );
    }
  }

  // Process any pending autofill saves queued by SaveAuthActivity
  await AutofillCacheService.processPendingSaves();

  // Ensure autofill cache is up to date on startup
  await AutofillCacheService.writeCache();

  runApp(
    const ProviderScope(
      child: OnePassApp(),
    ),
  );
}


class OnePassApp extends ConsumerStatefulWidget {
  const OnePassApp({super.key});

  @override
  ConsumerState<OnePassApp> createState() => _OnePassAppState();
}

class _OnePassAppState extends ConsumerState<OnePassApp> with WidgetsBindingObserver {
  bool _isProcessingPendingSaves = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Process any pending autofill saves when app comes to foreground
      _processPendingAutofillSaves();
    }
  }

  Future<void> _processPendingAutofillSaves() async {
    if (!Platform.isAndroid || _isProcessingPendingSaves) return;
    _isProcessingPendingSaves = true;
    try {
      final repository = ref.read(vaultRepositoryProvider);
      final importedCount = await AutofillCacheService.processPendingSaves(
        repository: repository,
      );
      if (importedCount > 0 && mounted) {
        ref.invalidate(vaultProvider);
        ref.invalidate(trashProvider);
        await ref.read(syncProvider.notifier).triggerSync();
      }
    } finally {
      _isProcessingPendingSaves = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '1Pass',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: const AuthGate(),
    );
  }
}
