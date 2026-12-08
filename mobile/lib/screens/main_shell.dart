import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../widgets/common_widgets.dart';
import 'history_screen.dart';
import 'library_hub_screen.dart';
import 'profiles_screen.dart';
import 'scan_hub_screen.dart';

class MainShell extends StatefulWidget {
  final AppState appState;
  const MainShell({super.key, required this.appState});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = widget.appState.l10n;
    final user = widget.appState.user;

    final pages = [
      // Tab 0: Home Dashboard
      ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '${l10n.t('welcome')}, ${user?.name ?? 'Guest'}',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(l10n.t('tagline'), style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          SmartFoodCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                  child: Icon(Icons.eco, color: Theme.of(context).colorScheme.onPrimaryContainer),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Food Intelligence Hub',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      const Text('Scan a label, barcode, or enter ingredients for personalized AI/ML screening.'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Quick Actions',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.35,
            children: [
              _QuickActionTile(
                icon: Icons.camera_alt_outlined,
                title: 'Scan Food Label',
                subtitle: 'Camera OCR & ML',
                onTap: () => _openScanFlow(
                  context,
                  title: 'Scan Food Label',
                  mode: ScanMode.image,
                  autoPick: ImageSource.camera,
                ),
              ),
              _QuickActionTile(
                icon: Icons.qr_code_scanner,
                title: 'Scan Barcode',
                subtitle: 'EAN / UPC lookup',
                onTap: () => _openScanFlow(
                  context,
                  title: 'Scan Barcode',
                  mode: ScanMode.barcode,
                ),
              ),
              _QuickActionTile(
                icon: Icons.photo_library_outlined,
                title: 'Upload Image',
                subtitle: 'Pick from gallery',
                onTap: () => _openScanFlow(
                  context,
                  title: 'Upload Food Image',
                  mode: ScanMode.image,
                  autoPick: ImageSource.gallery,
                ),
              ),
              _QuickActionTile(
                icon: Icons.edit_note,
                title: 'Manual Entry',
                subtitle: 'Type ingredients',
                onTap: () => _openScanFlow(
                  context,
                  title: 'Manual Food Entry',
                  mode: ScanMode.manual,
                ),
              ),
              _QuickActionTile(
                icon: Icons.search,
                title: 'Search Products',
                subtitle: 'Catalog & OFF',
                onTap: () => _openScanFlow(
                  context,
                  title: 'Search Products',
                  mode: ScanMode.search,
                ),
              ),
              _QuickActionTile(
                icon: Icons.favorite_outline,
                title: 'Health Profile',
                subtitle: widget.appState.selectedProfileLabel,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => ProfilesScreen(appState: widget.appState)),
                ),
              ),
            ],
          ),
        ],
      ),
      // Tab 1: History
      HistoryScreen(appState: widget.appState),
      // Tab 2: Scan
      ScanHubScreen(appState: widget.appState),
      // Tab 3: Saved / Library Hub (Saved Products, Grocery Lists, PDF Reports, Complaints)
      LibraryHubScreen(appState: widget.appState),
      // Tab 4: Profile & Settings
      ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SmartFoodCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(user?.name ?? '', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(user?.email ?? ''),
                Text(user?.phone ?? ''),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SmartFoodCard(
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.favorite_outline),
                  title: const Text('Health & Family Profiles'),
                  subtitle: Text('Active: ${widget.appState.selectedProfileLabel}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => ProfilesScreen(appState: widget.appState)),
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.t('darkMode')),
                  value: widget.appState.themeMode == ThemeMode.dark,
                  onChanged: widget.appState.toggleDarkMode,
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.t('language')),
                  trailing: DropdownButton<String>(
                    value: widget.appState.languageCode,
                    items: AppL10n.supportedLanguages
                        .map((lang) => DropdownMenuItem(value: lang['code'], child: Text(lang['label']!)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) widget.appState.setLanguage(v);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: widget.appState.logout,
            icon: const Icon(Icons.logout),
            label: Text(l10n.t('logout')),
          ),
        ],
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('appName'))),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: l10n.t('navHome')),
          NavigationDestination(icon: const Icon(Icons.history_outlined), selectedIcon: const Icon(Icons.history), label: l10n.t('navHistory')),
          NavigationDestination(icon: const Icon(Icons.qr_code_scanner), label: l10n.t('navScan')),
          NavigationDestination(icon: const Icon(Icons.bookmark_outline), selectedIcon: const Icon(Icons.bookmark), label: l10n.t('navSaved')),
          NavigationDestination(icon: const Icon(Icons.person_outline), selectedIcon: const Icon(Icons.person), label: l10n.t('navProfile')),
        ],
      ),
    );
  }

  void _openScanFlow(
    BuildContext context, {
    required String title,
    required ScanMode mode,
    ImageSource? autoPick,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScanFlowPage(
          appState: widget.appState,
          title: title,
          initialMode: mode,
          autoPickSource: autoPick,
        ),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 26, color: scheme.primary),
              const SizedBox(height: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
