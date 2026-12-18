import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/vpn_controller.dart';
import '../services/models.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/country_flag.dart';
import '../widgets/ms_icon.dart';
import '../widgets/veloce_widgets.dart';
import 'my_servers_screen.dart';

enum LocationTab { locations, favorite, recent }

class LocationsScreen extends StatefulWidget {
  const LocationsScreen({super.key});

  @override
  State<LocationsScreen> createState() => _LocationsScreenState();
}

class _LocationsScreenState extends State<LocationsScreen> {
  LocationTab _activeTab = LocationTab.locations;
  String _search = '';
  String? _openCountry;
  final Set<String> _testingIds = {};
  bool _isTestingBatch = false;

  late VpnController vpn;

  @override
  void initState() {
    super.initState();
    vpn = context.read<VpnController>();
    if (!vpn.isLocationsLoaded) {
      vpn.preloadLocations().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  Future<void> _retryLoad() async {
    await vpn.preloadLocations(force: true);
    if (mounted) setState(() {});
  }

  Future<void> _testAllPings() async {
    if (_isTestingBatch) return;
    setState(() => _isTestingBatch = true);

    final allLocs = vpn.cachedLocations.expand((c) => c.locations).toList();
    setState(() {
      _testingIds.addAll(allLocs.map((l) => l.id));
    });

    await vpn.pingLocationsInParallel(
      allLocs,
      concurrency: 4,
      onProgress: (loc) {
        if (mounted) {
          setState(() {
            _testingIds.remove(loc.id);
          });
        }
      },
    );

    if (mounted) {
      setState(() {
        _testingIds.clear();
        _isTestingBatch = false;
      });
    }
  }

  Future<void> _testSinglePing(CityLocation loc) async {
    if (_testingIds.contains(loc.id)) return;
    setState(() => _testingIds.add(loc.id));
    final ms = await vpn.pingLocation(loc.id);
    if (mounted) {
      setState(() {
        loc.ping = ms;
        loc.unreachable = (ms == null);
        _testingIds.remove(loc.id);
      });
    }
  }

  Future<void> _select(CityLocation loc) async {
    final meta = SelectedLocationMeta(
      id: loc.id,
      country: loc.country,
      city: loc.city,
      countryCode: loc.countryCode,
      protocol: loc.protocol,
    );

    // The selected server and the server actually carrying the tunnel must
    // not diverge, including while native is reconnecting. The controller
    // handles selection without starting a tunnel when disconnected.
    final split = context.read<SplitTunnelingController>();
    final ok = await vpn.switchLocation(meta, split);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      _showVpnError();
    }
  }

  void _showVpnError() {
    if (!mounted || vpn.lastErrorKind == null) return;
    final t = context.read<I18n>();
    final message = switch (vpn.lastErrorKind!) {
      VpnErrorKind.configFailed => t.t('errConfigFailed'),
      VpnErrorKind.adblockFailed => t.t('errAdblockConfig'),
      VpnErrorKind.permissionDenied => t.t('errPermissionDenied'),
      VpnErrorKind.startFailed => t.t('errStartFailed'),
      VpnErrorKind.stopFailed => t.t('errStopFailed'),
      VpnErrorKind.reconnectFailed => t.t('errReconnectFailed'),
      VpnErrorKind.emptyInclusiveSelection => t.t('errEmptyInclusive'),
      VpnErrorKind.unknown => t.t('errUnknown'),
    };
    vpn.clearError();
    _snack(message);
  }

  void _snack(String message) {
    if (!mounted) return;
    final colors = context.read<ThemeController>().colors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: AppText.bodyMd(colors.text)),
          backgroundColor: colors.surfaceContainerHigh,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _selectOptimal() {
    final best = vpn.getOptimalLocation();
    if (best != null) {
      _select(best);
      return;
    }
    _snack(context.read<I18n>().t('pingFirst'));
  }

  Color _getPingColor(int ping, AppColors colors) {
    if (ping < 700) return colors.tertiary;
    if (ping < 1000) return colors.secondary;
    return colors.error;
  }

  List<CountryGroup> get _filteredGroups {
    final groups = vpn.cachedLocations;
    if (_search.isEmpty) return groups;
    final q = _search.toLowerCase();
    return groups
        .map((c) {
          final nameMatch = c.countryName.toLowerCase().contains(q);
          final locs = c.locations
              .where((l) => nameMatch || l.city.toLowerCase().contains(q))
              .toList();
          if (locs.isEmpty) return null;
          return CountryGroup(
            countryName: c.countryName,
            countryCode: c.countryCode,
            locations: locs,
          );
        })
        .whereType<CountryGroup>()
        .toList();
  }

  List<CityLocation> get _favoriteLocations {
    final all = vpn.cachedLocations.expand((c) => c.locations).toList();
    return all.where((l) => vpn.favoriteIds.contains(l.id)).toList();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when the background preload (started from the splash screen)
    // completes, and when another screen changes the connected server.
    vpn = context.watch<VpnController>();
    final colors = context.watch<ThemeController>().colors;
    final t = context.watch<I18n>();

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              VPageHeader(
                title: t.t('location'),
                leadingIcon: Ms.public,
                closeIcon: Ms.close,
                actions: [
                  VIconButton(
                    icon: Ms.dns,
                    tooltip: t.t('myServers'),
                    onPressed: () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute(builder: (_) => const MyServersScreen())),
                  ),
                  VIconButton(
                    icon: _isTestingBatch ? Ms.refresh : Ms.bolt,
                    color: _isTestingBatch ? colors.textSecondary : colors.secondary,
                    tooltip: t.t('pingAll'),
                    onPressed: vpn.cachedLocations.isEmpty ? null : _testAllPings,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              VSegmentedTabs<LocationTab>(
                values: const [LocationTab.locations, LocationTab.favorite, LocationTab.recent],
                labels: [t.t('locations'), t.t('favorite'), t.t('recent')],
                selected: _activeTab,
                onChanged: (tab) => setState(() => _activeTab = tab),
              ),
              if (vpn.usingCachedLocations) ...[
                const SizedBox(height: 12),
                VNoticeStrip(
                  icon: Ms.cloudOff,
                  color: colors.warning,
                  message: t.t('staleData'),
                  action: InkWell(
                    onTap: _retryLoad,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(t.t('retry'), style: AppText.labelSm(colors.primary)),
                    ),
                  ),
                ),
              ],
              if (_activeTab == LocationTab.locations) ...[
                const SizedBox(height: 16),
                VSearchField(
                  hint: t.t('searchPlaceholder'),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ],
              const SizedBox(height: 16),
              Expanded(
                child: vpn.loadFailed
                    ? _buildLoadError(colors, t)
                    : (vpn.isLoadingLocations && vpn.cachedLocations.isEmpty)
                        ? Center(child: CircularProgressIndicator(color: colors.primary))
                        : _buildTabContent(colors, t),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadError(AppColors colors, I18n t) {
    return Center(
      child: VCard(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MsIcon(Ms.cloudOff, size: 28, color: colors.error),
            const SizedBox(height: 12),
            Text(
              t.t('loadError'),
              textAlign: TextAlign.center,
              style: AppText.bodyMd(colors.textSecondary),
            ),
            const SizedBox(height: 16),
            VPrimaryButton(
              label: t.t('retry'),
              icon: Ms.refresh,
              expand: false,
              onPressed: _retryLoad,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabContent(AppColors colors, I18n t) {
    switch (_activeTab) {
      case LocationTab.locations:
        final groups = _filteredGroups;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _buildOptimalCard(colors, t),
            const SizedBox(height: 12),
            for (var i = 0; i < groups.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _buildCountryAccordion(groups[i], colors, t),
            ],
          ],
        );
      case LocationTab.favorite:
        final favs = _favoriteLocations;
        if (favs.isEmpty) return _buildEmptyTab(colors, t.t('noFavorites'), Ms.star);
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: favs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) => _buildLocationCard(favs[i], colors, t),
        );
      case LocationTab.recent:
        if (vpn.recentLocations.isEmpty) {
          return _buildEmptyTab(colors, t.t('noRecents'), Ms.speed);
        }
        return ListView.separated(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: vpn.recentLocations.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final rec = vpn.recentLocations[i];
            final matched = vpn.cachedLocations
                .expand((c) => c.locations)
                .firstWhere(
                  (l) => l.id == rec.id,
                  orElse: () => CityLocation(
                    id: rec.id,
                    city: rec.city,
                    country: rec.country,
                    countryCode: rec.countryCode,
                  ),
                );
            return _buildLocationCard(matched, colors, t);
          },
        );
    }
  }

  Widget _buildEmptyTab(AppColors colors, String message, IconData icon) {
    return Center(
      child: VEmptyPanel(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                shape: BoxShape.circle,
                border: Border.all(color: colors.border),
              ),
              child: Center(child: MsIcon(icon, size: 22, color: colors.textSecondary)),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.bodyMd(colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  // ── کارت بهترین لوکیشن (Optimal) ─────────────────────────────────────────
  Widget _buildOptimalCard(AppColors colors, I18n t) {
    final best = vpn.getOptimalLocation();
    final isSelected = vpn.selectedMeta != null && best != null && vpn.selectedMeta!.id == best.id;
    final isActive =
        vpn.status == ConnStatus.connected && vpn.connectedMeta != null && best != null && vpn.connectedMeta!.id == best.id;

    return VCard(
      color: colors.surfaceContainer,
      onTap: _selectOptimal,
      child: Row(
        children: [
          VIconTile(icon: Ms.bolt, foreground: colors.secondary, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        t.t('optimalLocation'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMd(colors.text),
                      ),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 8),
                      _buildActiveBadge(colors, t),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  best != null ? '${best.country} · ${best.city}' : t.t('fastestServer'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm(colors.textSecondary),
                ),
              ],
            ),
          ),
          if (best?.ping != null) ...[
            const SizedBox(width: 12),
            Text(
              '${best!.ping} ms',
              style: AppText.monoSm(_getPingColor(best.ping!, colors)),
            ),
          ] else if (isSelected) ...[
            const SizedBox(width: 12),
            MsIcon(Ms.check, size: 16, color: colors.primary),
          ],
        ],
      ),
    );
  }

  // ── آکاردئون هر کشور ────────────────────────────────────────────────────
  Widget _buildCountryAccordion(CountryGroup country, AppColors colors, I18n t) {
    final isOpen = _openCountry == country.countryCode;
    final hasActiveServer =
        vpn.status == ConnStatus.connected &&
        vpn.connectedMeta != null &&
        country.locations.any((l) => vpn.connectedMeta!.id == l.id);
    final count = country.locations.length;

    return VCard(
      padding: EdgeInsets.zero,
      clip: false,
      borderColor: hasActiveServer ? colors.tertiary.withValues(alpha: 0.6) : colors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadii.lg)),
            child: InkWell(
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadii.lg)),
              onTap: () => setState(() => _openCountry = isOpen ? null : country.countryCode),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    CountryFlag(countryCode: country.countryCode, width: 32, height: 24),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  country.countryName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.titleMd(colors.text),
                                ),
                              ),
                              if (hasActiveServer && !isOpen) ...[
                                const SizedBox(width: 8),
                                _buildActiveBadge(colors, t),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$count ${count == 1 ? t.t('locationSingular') : t.t('serversCount')}',
                            style: AppText.bodySm(colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    MsIcon(isOpen ? Ms.expandLess : Ms.expandMore, size: 18, color: colors.textSecondary),
                  ],
                ),
              ),
            ),
          ),
          if (isOpen)
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.cardInset,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(AppRadii.lg)),
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < country.locations.length; i++) ...[
                    if (i > 0) Container(height: 1, color: colors.border),
                    _buildLocationRow(country.locations[i], colors, t),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Server row inside an expanded country (design: dot, city, latency, star).
  Widget _buildLocationRow(CityLocation loc, AppColors colors, I18n t) {
    final isSelected = vpn.selectedMeta?.id == loc.id;
    final isActive = vpn.status == ConnStatus.connected && vpn.connectedMeta?.id == loc.id;
    final isFav = vpn.favoriteIds.contains(loc.id);
    final isTesting = _testingIds.contains(loc.id);
    final pingColor = loc.ping != null ? _getPingColor(loc.ping!, colors) : colors.textMuted;

    final dotColor = isActive
        ? colors.tertiary
        : isSelected
            ? colors.primaryContainer
            : loc.unreachable
                ? colors.error
                : loc.ping != null
                    ? pingColor
                    : colors.textMuted;

    return Opacity(
      opacity: loc.unreachable ? 0.7 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _select(loc),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.city,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyMd(isSelected ? colors.primary : colors.text),
                  ),
                ),
                const SizedBox(width: 8),
                if (isTesting)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: colors.textSecondary),
                  )
                else if (loc.unreachable)
                  Text(t.t('timeout'), style: AppText.monoSm(colors.error))
                else if (loc.ping != null)
                  GestureDetector(
                    onTap: () => _testSinglePing(loc),
                    behavior: HitTestBehavior.opaque,
                    child: Text('${loc.ping} ms', style: AppText.monoSm(pingColor)),
                  )
                else
                  InkWell(
                    onTap: () => _testSinglePing(loc),
                    borderRadius: BorderRadius.circular(AppRadii.full),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: MsIcon(Ms.speed, size: 16, color: colors.textSecondary),
                    ),
                  ),
                const SizedBox(width: 12),
                InkWell(
                  onTap: () async {
                    await vpn.toggleFavorite(loc.id);
                    if (mounted) setState(() {});
                  },
                  borderRadius: BorderRadius.circular(AppRadii.full),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: MsIcon(
                      Ms.star,
                      size: 16,
                      color: isFav ? colors.secondary : colors.textSecondary,
                      fill: isFav,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Standalone server card for the Favorites/Recent tabs.
  Widget _buildLocationCard(CityLocation loc, AppColors colors, I18n t) {
    final isSelected = vpn.selectedMeta?.id == loc.id;
    final isActive = vpn.status == ConnStatus.connected && vpn.connectedMeta?.id == loc.id;
    final isFav = vpn.favoriteIds.contains(loc.id);
    final isTesting = _testingIds.contains(loc.id);
    final pingColor = loc.ping != null ? _getPingColor(loc.ping!, colors) : colors.textSecondary;

    return VCard(
      onTap: () => _select(loc),
      borderColor: isActive ? colors.tertiary.withValues(alpha: 0.6) : colors.border,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          CountryFlag(countryCode: loc.countryCode, width: 32, height: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        loc.city,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMd(isSelected ? colors.primary : colors.text),
                      ),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 8),
                      _buildActiveBadge(colors, t),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  loc.country,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm(colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isTesting)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: colors.textSecondary),
            )
          else if (loc.unreachable)
            Text(t.t('timeout'), style: AppText.monoSm(colors.error))
          else if (loc.ping != null)
            GestureDetector(
              onTap: () => _testSinglePing(loc),
              behavior: HitTestBehavior.opaque,
              child: Text('${loc.ping} ms', style: AppText.monoSm(pingColor)),
            )
          else
            InkWell(
              onTap: () => _testSinglePing(loc),
              borderRadius: BorderRadius.circular(AppRadii.full),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: MsIcon(Ms.speed, size: 16, color: colors.textSecondary),
              ),
            ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () async {
              await vpn.toggleFavorite(loc.id);
              if (mounted) setState(() {});
            },
            borderRadius: BorderRadius.circular(AppRadii.full),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: MsIcon(
                Ms.star,
                size: 16,
                color: isFav ? colors.secondary : colors.textSecondary,
                fill: isFav,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveBadge(AppColors colors, I18n t) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.tertiary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: colors.tertiary.withValues(alpha: 0.45)),
      ),
      child: Text(
        t.t('activeShort'),
        style: AppText.labelSm(colors.tertiary).copyWith(fontSize: 10),
      ),
    );
  }
}
