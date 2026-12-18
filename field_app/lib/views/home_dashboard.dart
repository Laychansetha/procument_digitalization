import 'dart:io';
import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../config/theme.dart';
import '../database/app_database.dart';
import '../database/config_dao.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/sync_service.dart';
import '../utils/app_notification.dart';
import 'auth/login_screen.dart';
import 'specs/specs_form_screen.dart';
import 'farmers/farmer_form_screen.dart';
import 'purchases/purchase_form_screen.dart';
import 'transport/transport_form_screen.dart';

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({super.key});

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  int _currentIndex = 0;
  final Set<int> _mountedTabs = {0};
  int _unsyncedCount = 0;
  bool _isSyncing = false;
  String _syncStatusMessage = '';
  String _userName = '';
  String _userRole = '';

  @override
  void initState() {
    super.initState();
    _loadUserInfo();
    _loadUnsyncedCount();
    AppDatabase.instance.dbChangeNotifier.addListener(_onDbChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initBackgroundRefresh();
      }
    });
  }

  Future<void> _initBackgroundRefresh() async {
    try {
      await ConfigDao.instance.fetchRemoteConfig();
      if (!mounted) return;
      await SyncService().downloadSharedFieldRecords();
    } catch (e) {
      debugPrint('⚠️ Background refresh skipped (offline/unstable network): $e');
    }
  }

  void _onDbChanged() {
    if (mounted) {
      _loadUnsyncedCount();
    }
  }

  @override
  void dispose() {
    AppDatabase.instance.dbChangeNotifier.removeListener(_onDbChanged);
    super.dispose();
  }

  Future<void> _loadUserInfo() async {
    try {
      final info = await AuthService.getUserInfo();
      if (mounted) {
        setState(() {
          _userName = info['name'] ?? 'Field Inspector';
          _userRole = info['role'] ?? 'FIELD';
        });
      }
    } catch (e) {
      debugPrint('⚠️ Error loading user info: $e');
    }
  }

  Future<void> _loadUnsyncedCount() async {
    try {
      final count = await AppDatabase.instance.getUnsyncedCount();
      if (mounted) {
        setState(() {
          _unsyncedCount = count;
        });
      }
    } catch (e) {
      debugPrint('⚠️ Error loading unsynced count: $e');
    }
  }

  Future<void> _triggerSync({bool masterOnly = false}) async {
    if (_isSyncing) return;

    setState(() {
      _isSyncing = true;
      _syncStatusMessage = masterOnly
          ? 'Downloading latest Master Data, Prices & Specs from server...'
          : 'Updating Master Config & Syncing Offline Records...';
    });

    try {
      await ConfigDao.instance.fetchRemoteConfig(force: true);

      if (masterOnly) {
        final sharedRes = await SyncService().downloadSharedFieldRecords(
          onProgress: (status) {
            if (mounted) {
              setState(() {
                _syncStatusMessage = status;
              });
            }
          },
        );
        final totalShared = sharedRes.specsCount + sharedRes.farmersCount;
        final finalMsg = sharedRes.hasError
            ? '⚠️ Partial update — check internet connection and retry.'
            : (totalShared > 0
                ? '✅ Master Data & $totalShared shared site record(s) (${sharedRes.specsCount} Specs, ${sharedRes.farmersCount} Farmers) updated.'
                : '✅ Master Data, Prices & Paddy Specs updated successfully from central server.');
        if (mounted) {
          setState(() {
            _isSyncing = false;
            _syncStatusMessage = finalMsg;
          });
          if (sharedRes.hasError) {
            AppNotification.showError(context, 'Network issue during update');
          } else {
            AppNotification.showSuccess(context, 'Master & Site Data Updated');
          }
        }
        Future.delayed(const Duration(seconds: 4), () {
          if (mounted && _syncStatusMessage == finalMsg) {
            setState(() {
              _syncStatusMessage = '';
            });
          }
        });
        return;
      }

      final syncService = SyncService();
      final result = await syncService.syncAllOfflineRecords(
        onProgress: (status) {
          if (mounted) {
            setState(() {
              _syncStatusMessage = status;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _isSyncing = false;
          _syncStatusMessage = result.message;
        });
      }

      // Auto-dismiss sync status banner after 4 seconds
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted && _syncStatusMessage == result.message) {
          setState(() {
            _syncStatusMessage = '';
          });
        }
      });

      await _loadUnsyncedCount();

      if (mounted) {
        if (result.syncedCount > 0) {
          AppNotification.showSuccess(context, 'Synced');
        } else if (result.errorCount > 0) {
          AppNotification.showError(context, result.message);
        } else {
          AppNotification.showInfo(context, result.message.contains('No') ? 'Master Config & Records Up to Date' : 'Synced');
        }
      }
    } catch (e) {
      debugPrint('⚠️ Unexpected sync error: $e');
      if (mounted) {
        setState(() {
          _isSyncing = false;
          _syncStatusMessage = '⚠️ Sync interrupted due to network error. Your offline records are safely stored.';
        });
        AppNotification.showError(context, 'Sync interrupted — local data preserved');
      }
    } finally {
      if (mounted && _isSyncing) {
        setState(() {
          _isSyncing = false;
        });
      }
    }
  }

  Future<void> _confirmLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.logout, color: AppTheme.errorRed, size: 22),
            SizedBox(width: 8),
            Text('Log Out?', style: TextStyle(color: AppTheme.textWhite, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text(
          'Are you sure you want to log out of account "$_userName"?\n\nYou will need to enter your password again to log back in.',
          style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorRed,
            ),
            child: const Text('Log Out', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await AuthService.logout();
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    }
  }

  Future<void> _confirmClearSyncedData() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.cleaning_services, color: AppTheme.skyBlue, size: 22),
            SizedBox(width: 8),
            Text('Clear Synced Records?', style: TextStyle(color: AppTheme.textWhite, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This will remove all records (Quality Specs, Farmer Profiles, Purchases, and Transports) that have ALREADY been successfully synced to the central database to free up device storage space.',
              style: TextStyle(color: AppTheme.textWhite, fontSize: 12),
            ),
            SizedBox(height: 12),
            Text(
              '⚠️ Records that are still pending or have not yet been synced will NOT be deleted.',
              style: TextStyle(color: AppTheme.amberGold, fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.cleaning_services, size: 14, color: Color(0xFF0B0F19)),
            label: const Text('Clear', style: TextStyle(color: Color(0xFF0B0F19), fontWeight: FontWeight.bold, fontSize: 13)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.skyBlue,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final count = await AppDatabase.instance.clearSyncedData();
      await _loadUnsyncedCount();
      if (mounted) {
        AppNotification.showSuccess(
          context,
          count > 0
              ? '🧹 Cleared $count synchronized record(s) from device.'
              : 'No synchronized records to clear. Device storage is clean.',
        );
        setState(() {});
      }
    }
  }

  void _openServerSettingsModal() {
    final urlController = TextEditingController(text: AppConfig.baseUrl);
    bool isTesting = false;
    String testResult = '';
    bool testSuccess = false;
    bool dialogOpen = true;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            void safeSetModalState(VoidCallback fn) {
              if (dialogOpen) setModalState(fn);
            }
            return Dialog(
              backgroundColor: AppTheme.cardBackground,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              child: Container(
                padding: const EdgeInsets.all(20),
                constraints: const BoxConstraints(maxWidth: 450),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.settings, color: AppTheme.skyBlue, size: 22),
                            SizedBox(width: 8),
                            Text(
                              'Server IP & Connection',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textWhite),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: AppTheme.textMuted),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Production Cloud URL (https://procurement.icsserver.com) or local LAN IP:',
                      style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                    ),
                    const SizedBox(height: 14),

                    TextFormField(
                      controller: urlController,
                      decoration: InputDecoration(
                        labelText: 'SERVER BASE URL',
                        hintText: 'https://procurement.icsserver.com',
                        prefixIcon: const Icon(Icons.cloud_done_outlined, color: AppTheme.skyBlue, size: 18),
                        suffixIcon: IconButton(
                          tooltip: 'Reset to Production Server',
                          icon: const Icon(Icons.restore, color: AppTheme.amberGold, size: 18),
                          onPressed: () {
                            urlController.text = 'https://procurement.icsserver.com';
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (testResult.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: testSuccess ? AppTheme.emeraldPrimary.withOpacity(0.15) : AppTheme.errorRed.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: testSuccess ? AppTheme.emeraldPrimary : AppTheme.errorRed),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              testSuccess ? Icons.check_circle : Icons.error_outline,
                              color: testSuccess ? AppTheme.emeraldLight : AppTheme.errorRed,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                testResult,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: testSuccess ? AppTheme.emeraldLight : AppTheme.errorRed,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isTesting
                                ? null
                                : () async {
                                    safeSetModalState(() {
                                      isTesting = true;
                                      testResult = 'Testing connection to server...';
                                      testSuccess = false;
                                    });

                                    String inputUrl = urlController.text.trim();
                                    if (!inputUrl.startsWith('http://') && !inputUrl.startsWith('https://')) {
                                      inputUrl = 'http://$inputUrl';
                                    }
                                    if (inputUrl.endsWith('/')) {
                                      inputUrl = inputUrl.substring(0, inputUrl.length - 1);
                                    }

                                    try {
                                      final uri = Uri.parse('$inputUrl/api/config');
                                      final res = await ApiService.sharedClient.get(uri).timeout(const Duration(seconds: 8));
                                      if (res.statusCode == 200 || res.statusCode == 401) {
                                        safeSetModalState(() {
                                          isTesting = false;
                                          testSuccess = true;
                                          testResult = '✅ Connected successfully to server at $inputUrl!';
                                        });
                                      } else {
                                        safeSetModalState(() {
                                          isTesting = false;
                                          testSuccess = false;
                                          testResult = '❌ Server returned HTTP ${res.statusCode}. Check URL.';
                                        });
                                      }
                                    } on SocketException {
                                      safeSetModalState(() {
                                        isTesting = false;
                                        testSuccess = false;
                                        testResult = '❌ Cannot reach $inputUrl. Check Wi-Fi & Windows Firewall on port 3000.';
                                      });
                                    } catch (e) {
                                      safeSetModalState(() {
                                        isTesting = false;
                                        testSuccess = false;
                                        testResult = '❌ Connection failed ($e). Check server IP & Wi-Fi.';
                                      });
                                    }
                                  },
                            icon: isTesting
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.skyBlue))
                                : const Icon(Icons.wifi_find, size: 16, color: AppTheme.skyBlue),
                            label: const Text('Test Connection', style: TextStyle(fontSize: 11, color: AppTheme.skyBlue)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: AppTheme.skyBlue),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              final navigator = Navigator.of(ctx);
                              final messenger = ScaffoldMessenger.of(this.context);
                              await AppConfig.saveBaseUrl(urlController.text.trim());
                              if (ctx.mounted) {
                                navigator.pop();
                              }
                              if (mounted) {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text('✅ Server URL updated to: ${AppConfig.baseUrl}'),
                                    backgroundColor: AppTheme.emeraldPrimary,
                                  ),
                                );
                              }
                              _triggerSync();
                            },
                            icon: const Icon(Icons.save, size: 16, color: Color(0xFF0B0F19)),
                            label: const Text('Save & Sync', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0B0F19))),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.emeraldPrimary,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Divider(color: Colors.white10),
                    const SizedBox(height: 12),
                    
                    // Explicit Action 1: Update / Refresh Master Data
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _triggerSync(masterOnly: true);
                        },
                        icon: const Icon(Icons.sync, size: 16, color: Color(0xFF0B0F19)),
                        label: const Text('Update / Refresh Master Data', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0B0F19))),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.emeraldPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Explicit Action 2: Clear Synced Records
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _confirmClearSyncedData();
                        },
                        icon: const Icon(Icons.cleaning_services_outlined, size: 16, color: AppTheme.skyBlue),
                        label: const Text('Clear Synced Records', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.skyBlue)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppTheme.skyBlue),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      dialogOpen = false;
      urlController.dispose();
    });
  }

  final List<Widget> _tabs = [
    const SpecsFormScreen(),
    const FarmerFormScreen(),
    const PurchaseFormScreen(),
    const TransportFormScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            const Icon(Icons.grass, color: AppTheme.emeraldPrimary, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'FIELD DEPARTMENT',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppTheme.textWhite, letterSpacing: 0.5),
                  ),
                  if (_userName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1.0),
                      child: Text(
                        '👤 $_userName ($_userRole)',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10, color: AppTheme.skyBlue, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        actions: [
          // Clear Synced Records Icon Button (🧹)
          IconButton(
            icon: const Icon(Icons.cleaning_services_outlined, color: AppTheme.skyBlue, size: 19),
            onPressed: _confirmClearSyncedData,
            tooltip: 'Clear Synced Records',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 2),
          // Server Settings Icon (⚙️)
          IconButton(
            icon: const Icon(Icons.settings, color: AppTheme.skyBlue, size: 19),
            onPressed: _openServerSettingsModal,
            tooltip: 'Server Connection Settings',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 4),
          // Sync Badge & Button
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: InkWell(
              onTap: _isSyncing ? null : _triggerSync,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _unsyncedCount > 0 ? AppTheme.amberGold.withOpacity(0.2) : Colors.white10,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _unsyncedCount > 0 ? AppTheme.amberGold : Colors.white24,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _isSyncing
                        ? const SizedBox(
                            width: 11,
                            height: 11,
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.skyBlue),
                          )
                        : Icon(
                            Icons.cloud_sync,
                            size: 14,
                            color: _unsyncedCount > 0 ? AppTheme.amberGold : AppTheme.emeraldLight,
                          ),
                    const SizedBox(width: 4),
                    Text(
                      _unsyncedCount > 0 ? '$_unsyncedCount Pending' : 'Synced',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _unsyncedCount > 0 ? AppTheme.amberGold : AppTheme.emeraldLight,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Logout Icon (🚪)
          IconButton(
            icon: const Icon(Icons.logout, color: AppTheme.errorRed, size: 19),
            onPressed: _confirmLogout,
            tooltip: 'Log Out Account',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.only(right: 8),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_syncStatusMessage.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: AppTheme.skyBlue.withOpacity(0.15),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, size: 14, color: AppTheme.skyBlue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _syncStatusMessage,
                      style: const TextStyle(fontSize: 11, color: AppTheme.skyBlue, fontWeight: FontWeight.bold),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _syncStatusMessage = ''),
                    child: const Padding(
                      padding: EdgeInsets.all(4.0),
                      child: Icon(Icons.close, size: 14, color: AppTheme.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: List<Widget>.generate(
                _tabs.length,
                (i) => _mountedTabs.contains(i) ? _tabs[i] : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _mountedTabs.add(index);
            _currentIndex = index;
          });
        },
        backgroundColor: AppTheme.cardBackground,
        selectedItemColor: AppTheme.emeraldPrimary,
        unselectedItemColor: AppTheme.textMuted,
        type: BottomNavigationBarType.fixed,
        selectedFontSize: 11,
        unselectedFontSize: 11,
        items: const [
          BottomNavigationBarViewItem(icon: Icon(Icons.analytics_outlined), label: 'Specs'),
          BottomNavigationBarViewItem(icon: Icon(Icons.account_balance_wallet_outlined), label: 'Farmers'),
          BottomNavigationBarViewItem(icon: Icon(Icons.scale_outlined), label: 'Purchases'),
          BottomNavigationBarViewItem(icon: Icon(Icons.local_shipping_outlined), label: 'Transport'),
        ],
      ),
    );
  }
}

class BottomNavigationBarViewItem extends BottomNavigationBarItem {
  const BottomNavigationBarViewItem({required super.icon, required String super.label});
}
