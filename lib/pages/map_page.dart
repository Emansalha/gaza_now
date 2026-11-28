import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../news/news_repository.dart';
import '../theme.dart';
import 'list_pages.dart';

/// Map tiles come from the internet; widget tests turn them off.
bool mapTilesAvailable = true;

/// A real, zoomable map (OpenStreetMap) of the Gaza Strip.
/// - The search icon finds any place (street, neighbourhood, city) and flies there.
/// - Each governorate shows how many current stories mention it; tap to read them.
class MapPage extends StatefulWidget {
  const MapPage({super.key});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _Gov {
  final String name;
  final LatLng at;
  final Color color;
  const _Gov(this.name, this.at, this.color);
}

class _Place {
  final String name, detail;
  final LatLng at;
  const _Place(this.name, this.detail, this.at);
}

class _MapPageState extends State<MapPage> {
  static const _gaza = LatLng(31.41, 34.37);
  static const _govs = [
    _Gov('شمال غزة', LatLng(31.535, 34.505), Color(0xFF0B6E79)),
    _Gov('مدينة غزة', LatLng(31.502, 34.455), Color(0xFF087D89)),
    _Gov('دير البلح', LatLng(31.418, 34.352), Color(0xFF16949E)),
    _Gov('خانيونس', LatLng(31.346, 34.306), Color(0xFF2AA8A8)),
    _Gov('رفح', LatLng(31.287, 34.255), Color(0xFF47B9A9)),
  ];

  final _map = MapController();
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false, _loading = false;
  String? _error;
  List<_Place> _results = [];
  _Place? _picked;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _openGov(String g) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ArticleListPage(title: 'أخبار $g', articlesOf: (r) => r.forGovernorate(g))),
      );

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (_searching) {
        _focus.requestFocus();
      } else {
        _query.clear();
        _results = [];
        _error = null;
        _focus.unfocus();
      }
    });
  }

  void _onTyping(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => _search(q));
  }

  /// Place search with OpenStreetMap's free geocoder (Nominatim).
  /// Results near Gaza come first, but anywhere in the world can be found.
  Future<void> _search(String q) async {
    q = q.trim();
    if (q.length < 2) {
      setState(() => _results = []);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'jsonv2',
        'limit': '8',
        'accept-language': 'ar',
        'viewbox': '34.20,31.62,34.60,31.20',
      });
      final r = await http
          .get(uri, headers: {'User-Agent': 'GazaNow/1.8 (ps.gazanow.app)'})
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final list = (jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map<String, dynamic>>();
      final places = [
        for (final p in list)
          _Place(
            (p['name'] as String?)?.isNotEmpty == true ? p['name'] as String : (p['display_name'] as String).split('،').first,
            p['display_name'] as String? ?? '',
            LatLng(double.parse('${p['lat']}'), double.parse('${p['lon']}')),
          ),
      ];
      if (!mounted || _query.text.trim() != q) return;
      setState(() {
        _results = places;
        _error = places.isEmpty ? 'لا توجد نتائج لـ "$q"' : null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر البحث، تأكد من الاتصال بالإنترنت');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _go(_Place p) {
    _focus.unfocus();
    setState(() {
      _picked = p;
      _results = [];
    });
    _map.move(p.at, 15.5);
  }

  void _zoom(double by) {
    final cam = _map.camera;
    _map.move(cam.center, (cam.zoom + by).clamp(3, 18));
  }

  @override
  Widget build(BuildContext context) {
    final repo = NewsScope.of(context);
    final dark = context.isDark;
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _query,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                onChanged: _onTyping,
                onSubmitted: _search,
                decoration: const InputDecoration(
                  hintText: 'ابحث عن مكان، حي، شارع…',
                  border: InputBorder.none,
                ),
              )
            : const Text('خريطة غزة'),
        actions: [
          IconButton(
            tooltip: _searching ? 'إغلاق البحث' : 'بحث في الخريطة',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
        ],
      ),
      body: Stack(children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: _gaza,
            initialZoom: 10.6,
            minZoom: 3,
            maxZoom: 18,
            onTap: (_, __) => _focus.unfocus(),
          ),
          children: [
            if (mapTilesAvailable)
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'ps.gazanow.app',
                tileBuilder: dark ? _darkTiles : null,
              )
            else
              ColoredBox(color: dark ? const Color(0xFF1B2733) : const Color(0xFFE8EEF1), child: const SizedBox.expand()),
            MarkerLayer(markers: [
              for (final g in _govs)
                Marker(
                  point: g.at,
                  width: 120,
                  height: 58,
                  child: _GovPin(gov: g, count: repo.forGovernorate(g.name).length, onTap: () => _openGov(g.name)),
                ),
              if (_picked != null)
                Marker(
                  point: _picked!.at,
                  width: 200,
                  height: 74,
                  alignment: Alignment.topCenter,
                  child: _PlacePin(name: _picked!.name),
                ),
            ]),
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomLeft,
              attributions: [
                TextSourceAttribution(
                  'OpenStreetMap',
                  onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
                ),
              ],
            ),
          ],
        ),
        // Search results.
        if (_searching && (_loading || _error != null || _results.isNotEmpty))
          Positioned(
            top: 8,
            left: 12,
            right: 12,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 330),
                child: _loading && _results.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(18),
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: teal)),
                      )
                    : _error != null
                        ? ListTile(leading: const Icon(Icons.info_outline), title: Text(_error!))
                        : ListView.separated(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            itemCount: _results.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final p = _results[i];
                              return ListTile(
                                leading: const Icon(Icons.place_outlined, color: urgent),
                                title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(p.detail, maxLines: 2, overflow: TextOverflow.ellipsis),
                                onTap: () => _go(p),
                              );
                            },
                          ),
              ),
            ),
          ),
        // Zoom and "back to Gaza" buttons.
        PositionedDirectional(
          end: 12,
          bottom: 36,
          child: Column(children: [
            _MapButton(icon: Icons.add, tooltip: 'تكبير', onTap: () => _zoom(1)),
            const SizedBox(height: 8),
            _MapButton(icon: Icons.remove, tooltip: 'تصغير', onTap: () => _zoom(-1)),
            const SizedBox(height: 8),
            _MapButton(
              icon: Icons.center_focus_strong,
              tooltip: 'قطاع غزة',
              onTap: () => _map.move(_gaza, 10.6),
            ),
          ]),
        ),
      ]),
    );
  }

  static Widget _darkTiles(BuildContext context, Widget tile, TileImage image) => ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          -0.85, 0, 0, 0, 230, //
          0, -0.85, 0, 0, 235,
          0, 0, -0.85, 0, 245,
          0, 0, 0, 1, 0,
        ]),
        child: tile,
      );
}

class _GovPin extends StatelessWidget {
  final _Gov gov;
  final int count;
  final VoidCallback onTap;
  const _GovPin({required this.gov, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: gov.color,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(gov.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
              if (count > 0) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: urgent, borderRadius: BorderRadius.circular(10)),
                  child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                ),
              ],
            ]),
          ),
          Icon(Icons.arrow_drop_down, color: gov.color, size: 20),
        ]),
      );
}

class _PlacePin extends StatelessWidget {
  final String name;
  const _PlacePin({required this.name});

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
          ),
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
        ),
        const Icon(Icons.location_on, color: urgent, size: 38),
      ]);
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _MapButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        elevation: 4,
        shape: const CircleBorder(),
        color: Theme.of(context).colorScheme.surface,
        child: IconButton(icon: Icon(icon), tooltip: tooltip, onPressed: onTap),
      );
}
