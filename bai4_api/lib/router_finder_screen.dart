import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'database_helper.dart';
import 'favorites_screen.dart';

// ─── Vehicle types ───────────────────────────────────────────────────
enum VehicleType { driving, walking, bike }

class RouteFinderScreen extends StatefulWidget {
  @override
  _RouteFinderScreenState createState() => _RouteFinderScreenState();
}

class _RouteFinderScreenState extends State<RouteFinderScreen> {
  final Completer<GoogleMapController> _mapController = Completer();
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};

  final TextEditingController _startController = TextEditingController();
  final TextEditingController _endController   = TextEditingController();

  LatLng? _startLatLng;
  LatLng? _endLatLng;

  // Nominatim autocomplete
  List<Map<String, dynamic>> _startSuggestions = [];
  List<Map<String, dynamic>> _endSuggestions   = [];
  bool _showStartSuggestions = false;
  bool _showEndSuggestions   = false;
  Timer? _debounce;

  String _routeInfo = '';
  String _distance  = '';
  String _duration  = '';
  VehicleType _selectedVehicle = VehicleType.driving;
  bool _isLoading = false;

  static const CameraPosition _initialPosition = CameraPosition(
    target: LatLng(10.7769, 106.7009),
    zoom: 13,
  );

  // OSRM profile
  String get _osrmProfile {
    switch (_selectedVehicle) {
      case VehicleType.driving: return 'driving';
      case VehicleType.walking: return 'foot';
      case VehicleType.bike:    return 'driving'; // public OSRM has no bike profile
    }
  }

  final Map<VehicleType, String>   _vehicleLabels = {
    VehicleType.driving: 'Ô tô',
    VehicleType.walking: 'Đi bộ',
    VehicleType.bike:    'Xe máy',
  };
  final Map<VehicleType, IconData> _vehicleIcons = {
    VehicleType.driving: Icons.directions_car,
    VehicleType.walking: Icons.directions_walk,
    VehicleType.bike:    Icons.two_wheeler,
  };
  final Map<VehicleType, Color> _vehicleColors = {
    VehicleType.driving: Colors.blue,
    VehicleType.walking: Colors.green,
    VehicleType.bike:    Colors.orange,
  };

  // ─── Lifecycle ────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  // ─── Current Location ─────────────────────────────────────────────
  Future<void> _getCurrentLocation() async {
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
        if (perm == LocationPermission.denied) return;
      }
      if (perm == LocationPermission.deniedForever) return;

      Position pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      final latlng = LatLng(pos.latitude, pos.longitude);
      _startLatLng = latlng;

      // Reverse geocode with Nominatim (free, no key needed)
      final address = await _reverseGeocode(pos.latitude, pos.longitude);
      setState(() {
        _startController.text = address;
        _addMarker(latlng, 'start', 'Vị trí của bạn',
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen));
      });

      final ctrl = await _mapController.future;
      ctrl.animateCamera(
          CameraUpdate.newCameraPosition(CameraPosition(target: latlng, zoom: 14)));
    } catch (e) {
      debugPrint('Location error: $e');
    }
  }

  // ─── Nominatim Reverse Geocode ────────────────────────────────────
  Future<String> _reverseGeocode(double lat, double lng) async {
    try {
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse'
          '?lat=$lat&lon=$lng&format=json&accept-language=vi');
      final res = await http.get(uri,
          headers: {'User-Agent': 'RouteFinderApp/1.0'});
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        return data['display_name'] ??
            '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
      }
    } catch (e) {
      debugPrint('Reverse geocode error: $e');
    }
    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }

  // ─── Nominatim Autocomplete (debounced) ───────────────────────────
  void _onSearchChanged(String value, bool isStart) {
    _debounce?.cancel();
    if (isStart) _startLatLng = null; else _endLatLng = null;

    if (value.trim().length < 3) {
      setState(() {
        if (isStart) _showStartSuggestions = false;
        else         _showEndSuggestions   = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 600), () {
      _fetchSuggestions(value, isStart);
    });
  }

  Future<void> _fetchSuggestions(String query, bool isStart) async {
    try {
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/search'
          '?q=${Uri.encodeComponent(query)}'
          '&format=json&limit=5&accept-language=vi'
          '&countrycodes=vn');
      final res = await http.get(uri,
          headers: {'User-Agent': 'RouteFinderApp/1.0'});
      if (res.statusCode == 200) {
        final List list = jsonDecode(res.body);
        final suggestions = list.map((p) => {
          'display_name': p['display_name'] as String,
          'lat': double.parse(p['lat']),
          'lon': double.parse(p['lon']),
        }).toList();
        setState(() {
          if (isStart) {
            _startSuggestions = List<Map<String, dynamic>>.from(suggestions);
            _showStartSuggestions = suggestions.isNotEmpty;
          } else {
            _endSuggestions = List<Map<String, dynamic>>.from(suggestions);
            _showEndSuggestions = suggestions.isNotEmpty;
          }
        });
      }
    } catch (e) {
      debugPrint('Nominatim search error: $e');
    }
  }

  void _onSuggestionSelected(Map<String, dynamic> s, bool isStart) {
    final latlng = LatLng(s['lat'] as double, s['lon'] as double);
    final name   = s['display_name'] as String;

    setState(() {
      if (isStart) {
        _startController.text = name;
        _startLatLng          = latlng;
        _showStartSuggestions = false;
        _addMarker(latlng, 'start', 'Xuất phát',
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen));
      } else {
        _endController.text = name;
        _endLatLng          = latlng;
        _showEndSuggestions = false;
        _addMarker(latlng, 'end', 'Đích đến',
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed));
      }
    });
    _moveCameraToFitMarkers();
  }

  // ─── Parse "lat, lng" typed manually ─────────────────────────────
  // This keeps backward-compatibility with the original app
  LatLng? _parseCoord(String text) {
    final parts = text.split(',');
    if (parts.length == 2) {
      final lat = double.tryParse(parts[0].trim());
      final lng = double.tryParse(parts[1].trim());
      if (lat != null && lng != null) return LatLng(lat, lng);
    }
    return null;
  }

  // ─── Markers ──────────────────────────────────────────────────────
  void _addMarker(LatLng pos, String id, String title, BitmapDescriptor icon) {
    setState(() {
      _markers.removeWhere((m) => m.markerId.value == id);
      _markers.add(Marker(
        markerId: MarkerId(id),
        position: pos,
        infoWindow: InfoWindow(title: title),
        icon: icon,
      ));
    });
  }

  // ─── Find Route using OSRM (no API key needed) ───────────────────
  Future<void> _findRoute() async {
    // Priority: already-set LatLng → parse "lat,lng" → Nominatim geocode
    if (_startLatLng == null) {
      _startLatLng = _parseCoord(_startController.text);
    }
    if (_endLatLng == null) {
      _endLatLng = _parseCoord(_endController.text);
    }
    if (_startLatLng == null && _startController.text.trim().isNotEmpty) {
      _startLatLng = await _geocodeText(_startController.text);
    }
    if (_endLatLng == null && _endController.text.trim().isNotEmpty) {
      _endLatLng = await _geocodeText(_endController.text);
    }

    if (_startLatLng == null || _endLatLng == null) {
      _showSnackBar(
          'Vui lòng nhập địa chỉ hoặc tọa độ (lat, lng) hợp lệ', Colors.red);
      return;
    }

    setState(() { _isLoading = true; _polylines.clear(); _routeInfo = ''; });

    try {
      final uri = Uri.parse(
          'https://router.project-osrm.org/route/v1/$_osrmProfile/'
          '${_startLatLng!.longitude},${_startLatLng!.latitude};'
          '${_endLatLng!.longitude},${_endLatLng!.latitude}'
          '?overview=full&geometries=polyline');

      final res = await http.get(uri);
      if (res.statusCode == 200) {
        final data   = jsonDecode(res.body);
        final routes = data['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final route  = routes[0];
          final distKm = (route['distance'] / 1000).toStringAsFixed(1);
          final durMin = (route['duration'] / 60).round();
          final durStr = durMin >= 60
              ? '${durMin ~/ 60}g ${durMin % 60}p'
              : '${durMin}p';

          final points = _decodePolyline(route['geometry'] as String);
          final color  = _vehicleColors[_selectedVehicle]!;

          setState(() {
            _distance  = '${distKm}km';
            _duration  = durStr;
            _routeInfo =
                '${_vehicleLabels[_selectedVehicle]} • $_distance • $_duration';
            _polylines.add(Polyline(
              polylineId: PolylineId('route'),
              points: points,
              color: color,
              width: 5,
              patterns: _selectedVehicle == VehicleType.walking
                  ? [PatternItem.dot, PatternItem.gap(10)]
                  : [],
            ));
          });

          // Ensure markers are placed
          _addMarker(_startLatLng!, 'start', 'Xuất phát',
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen));
          _addMarker(_endLatLng!, 'end', 'Đích đến',
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed));
          _moveCameraToFitMarkers();
        } else {
          _showSnackBar('OSRM không tìm được tuyến đường', Colors.orange);
        }
      } else {
        _showSnackBar('Lỗi máy chủ OSRM: ${res.statusCode}', Colors.red);
      }
    } catch (e) {
      _showSnackBar('Lỗi kết nối: $e', Colors.red);
    } finally {
      setState(() => _isLoading = false);
    }
  }

  // Nominatim geocode text → LatLng (fallback when not from suggestion)
  Future<LatLng?> _geocodeText(String query) async {
    try {
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/search'
          '?q=${Uri.encodeComponent(query)}&format=json&limit=1');
      final res = await http.get(uri,
          headers: {'User-Agent': 'RouteFinderApp/1.0'});
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        if (list.isNotEmpty) {
          return LatLng(
            double.parse(list[0]['lat']),
            double.parse(list[0]['lon']),
          );
        }
      }
    } catch (_) {}
    return null;
  }

  // ─── Google Encoded Polyline decoder ─────────────────────────────
  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> pts = [];
    int i = 0, len = encoded.length, lat = 0, lng = 0;
    while (i < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(i++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      shift = 0; result = 0;
      do {
        b = encoded.codeUnitAt(i++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      pts.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return pts;
  }

  // ─── Camera ───────────────────────────────────────────────────────
  Future<void> _moveCameraToFitMarkers() async {
    if (_markers.isEmpty) return;
    final ctrl = await _mapController.future;
    if (_markers.length == 1) {
      ctrl.animateCamera(
          CameraUpdate.newLatLngZoom(_markers.first.position, 15));
      return;
    }
    double minLat =  90, maxLat = -90;
    double minLng = 180, maxLng = -180;
    for (final m in _markers) {
      if (m.position.latitude  < minLat) minLat = m.position.latitude;
      if (m.position.latitude  > maxLat) maxLat = m.position.latitude;
      if (m.position.longitude < minLng) minLng = m.position.longitude;
      if (m.position.longitude > maxLng) maxLng = m.position.longitude;
    }
    ctrl.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(minLat - 0.01, minLng - 0.01),
        northeast: LatLng(maxLat + 0.01, maxLng + 0.01),
      ),
      80,
    ));
  }

  // ─── Save / Load Favorites ────────────────────────────────────────
  void _saveToFavorites() {
    if (_startLatLng == null || _endLatLng == null || _routeInfo.isEmpty) {
      _showSnackBar('Tìm đường trước khi lưu', Colors.orange);
      return;
    }
    final nameCtrl = TextEditingController(
        text: '${_startController.text.split(',').first} → '
              '${_endController.text.split(',').first}');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Lưu tuyến yêu thích'),
        content: TextField(
          controller: nameCtrl,
          decoration: InputDecoration(
              labelText: 'Tên tuyến đường',
              border: OutlineInputBorder()),
          maxLength: 60,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text('Hủy')),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await DatabaseHelper.instance.insertRoute(FavoriteRoute(
                name: nameCtrl.text.isNotEmpty ? nameCtrl.text : 'Tuyến đường',
                startAddress: _startController.text,
                endAddress:   _endController.text,
                startLat: _startLatLng!.latitude,
                startLng: _startLatLng!.longitude,
                endLat:   _endLatLng!.latitude,
                endLng:   _endLatLng!.longitude,
                vehicleType: _selectedVehicle.name,
                distance: _distance,
                duration: _duration,
                savedAt:  DateTime.now(),
              ));
              _showSnackBar('Đã lưu vào yêu thích!', Colors.green);
            },
            child: Text('Lưu'),
          ),
        ],
      ),
    );
  }

  void _openFavorites() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FavoritesScreen(
          onRouteSelected: (route) {
            setState(() {
              _startController.text = route.startAddress;
              _endController.text   = route.endAddress;
              _startLatLng = LatLng(route.startLat, route.startLng);
              _endLatLng   = LatLng(route.endLat,   route.endLng);
              _selectedVehicle = VehicleType.values.firstWhere(
                  (v) => v.name == route.vehicleType,
                  orElse: () => VehicleType.driving);
              _addMarker(_startLatLng!, 'start', 'Xuất phát',
                  BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen));
              _addMarker(_endLatLng!, 'end', 'Đích đến',
                  BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed));
            });
            _findRoute();
          },
        ),
      ),
    );
  }

  void _clearAll() {
    setState(() {
      _startController.clear(); _endController.clear();
      _startLatLng = null; _endLatLng = null;
      _markers.clear(); _polylines.clear();
      _routeInfo = ''; _distance = ''; _duration = '';
      _showStartSuggestions = false; _showEndSuggestions = false;
    });
  }

  void _showSnackBar(String msg, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: color,
        duration: Duration(seconds: 2)));
  }

  // ─── Build ────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() {
        _showStartSuggestions = false;
        _showEndSuggestions   = false;
      }),
      child: Scaffold(
        appBar: AppBar(
          title: Text('Route Finder',
              style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.blue,
          foregroundColor: Colors.white,
          elevation: 0,
          actions: [
            IconButton(
                icon: Icon(Icons.favorite),
                onPressed: _openFavorites,
                tooltip: 'Yêu thích'),
            if (_routeInfo.isNotEmpty)
              IconButton(
                  icon: Icon(Icons.favorite_border),
                  onPressed: _saveToFavorites,
                  tooltip: 'Lưu tuyến'),
            IconButton(
                icon: Icon(Icons.clear_all),
                onPressed: _clearAll,
                tooltip: 'Xóa tất cả'),
          ],
        ),
        body: Column(
          children: [
            // ── Search panel ──────────────────────────────────────
            Container(
              color: Colors.blue,
              padding: EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(children: [
                _buildSearchField(
                  controller: _startController,
                  label: 'Xuất phát – địa chỉ hoặc lat, lng',
                  icon: Icons.trip_origin,
                  iconColor: Colors.green,
                  isStart: true,
                  suggestions: _startSuggestions,
                  showSuggestions: _showStartSuggestions,
                  onLocationTap: _getCurrentLocation,
                ),
                SizedBox(height: 6),
                _buildSearchField(
                  controller: _endController,
                  label: 'Đích đến – địa chỉ hoặc lat, lng',
                  icon: Icons.location_on,
                  iconColor: Colors.red,
                  isStart: false,
                  suggestions: _endSuggestions,
                  showSuggestions: _showEndSuggestions,
                ),
                SizedBox(height: 10),
                _buildVehicleSelector(),
                SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isLoading ? null : _findRoute,
                    icon: _isLoading
                        ? SizedBox(
                            width: 18, height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : Icon(Icons.directions),
                    label: Text(_isLoading ? 'Đang tìm...' : 'Tìm đường'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.blue,
                      padding: EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      textStyle: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ]),
            ),

            // ── Route info bar ────────────────────────────────────
            if (_routeInfo.isNotEmpty)
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                color: _vehicleColors[_selectedVehicle]!.withOpacity(0.12),
                child: Row(children: [
                  Icon(_vehicleIcons[_selectedVehicle]!,
                      color: _vehicleColors[_selectedVehicle], size: 20),
                  SizedBox(width: 8),
                  Text(_routeInfo,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _vehicleColors[_selectedVehicle],
                          fontSize: 14)),
                  Spacer(),
                  GestureDetector(
                    onTap: _saveToFavorites,
                    child: Row(children: [
                      Icon(Icons.favorite_border, color: Colors.red, size: 18),
                      SizedBox(width: 4),
                      Text('Lưu',
                          style: TextStyle(color: Colors.red, fontSize: 13)),
                    ]),
                  ),
                ]),
              ),

            // ── Map ───────────────────────────────────────────────
            Expanded(
              child: GoogleMap(
                initialCameraPosition: _initialPosition,
                markers: _markers,
                polylines: _polylines,
                myLocationEnabled: true,
                myLocationButtonEnabled: true,
                zoomControlsEnabled: true,
                onTap: (latlng) async {
                  setState(() {
                    _endLatLng = latlng;
                    _showStartSuggestions = false;
                    _showEndSuggestions   = false;
                  });
                  _addMarker(latlng, 'end', 'Đích đến',
                      BitmapDescriptor.defaultMarkerWithHue(
                          BitmapDescriptor.hueRed));
                  final addr = await _reverseGeocode(
                      latlng.latitude, latlng.longitude);
                  setState(() => _endController.text = addr);
                },
                onMapCreated: (c) => _mapController.complete(c),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Search field widget ──────────────────────────────────────────
  Widget _buildSearchField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required Color iconColor,
    required bool isStart,
    required List<Map<String, dynamic>> suggestions,
    required bool showSuggestions,
    VoidCallback? onLocationTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10)),
          child: TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: label,
              hintStyle: TextStyle(fontSize: 13),
              prefixIcon: Icon(icon, color: iconColor, size: 20),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (controller.text.isNotEmpty)
                    IconButton(
                      icon: Icon(Icons.clear, size: 18, color: Colors.grey),
                      onPressed: () {
                        controller.clear();
                        setState(() {
                          if (isStart) {
                            _startLatLng = null;
                            _showStartSuggestions = false;
                          } else {
                            _endLatLng = null;
                            _showEndSuggestions = false;
                          }
                        });
                      },
                    ),
                  if (onLocationTap != null)
                    IconButton(
                      icon: Icon(Icons.my_location,
                          size: 18, color: Colors.blue),
                      onPressed: onLocationTap,
                      tooltip: 'Vị trí hiện tại',
                    ),
                ],
              ),
              border: InputBorder.none,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              isDense: true,
            ),
            onChanged: (v) => _onSearchChanged(v, isStart),
          ),
        ),
        if (showSuggestions && suggestions.isNotEmpty)
          Container(
            margin: EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
            ),
            constraints: BoxConstraints(maxHeight: 200),
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: suggestions.length,
              separatorBuilder: (_, __) => Divider(height: 1),
              itemBuilder: (_, i) {
                final s = suggestions[i];
                return ListTile(
                  dense: true,
                  leading: Icon(Icons.place, size: 16, color: Colors.grey),
                  title: Text(s['display_name'],
                      style: TextStyle(fontSize: 12),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  onTap: () => _onSuggestionSelected(s, isStart),
                );
              },
            ),
          ),
      ],
    );
  }

  // ─── Vehicle selector widget ──────────────────────────────────────
  Widget _buildVehicleSelector() {
    return Row(
      children: VehicleType.values.map((v) {
        final sel = _selectedVehicle == v;
        return Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _selectedVehicle = v),
            child: AnimatedContainer(
              duration: Duration(milliseconds: 200),
              margin: EdgeInsets.symmetric(horizontal: 3),
              padding: EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: sel
                    ? Colors.white
                    : Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: sel ? Colors.blue : Colors.transparent,
                    width: 2),
              ),
              child: Column(children: [
                Icon(_vehicleIcons[v]!,
                    color: sel ? Colors.blue : Colors.white, size: 22),
                SizedBox(height: 2),
                Text(_vehicleLabels[v]!,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            sel ? FontWeight.bold : FontWeight.normal,
                        color: sel ? Colors.blue : Colors.white)),
              ]),
            ),
          ),
        );
      }).toList(),
    );
  }
}