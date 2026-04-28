import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class RouteFinderScreen extends StatefulWidget {
  @override
  _RouteFinderScreenState createState() => _RouteFinderScreenState();
}

class _RouteFinderScreenState extends State<RouteFinderScreen> {
  Completer<GoogleMapController> _controller = Completer();
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  TextEditingController _startController = TextEditingController();
  TextEditingController _endController = TextEditingController();
  String _routeInfo = ""; // Hiển thị khoảng cách & thời gian

  static final CameraPosition _initialPosition = CameraPosition(
    target: LatLng(10.7769, 106.7009),
    zoom: 12,
  );

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
  }

  Future<void> _getCurrentLocation() async {
    LocationPermission permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied) return;
    Position position = await Geolocator.getCurrentPosition();
    setState(() {
      _startController.text = "${position.latitude}, ${position.longitude}";
      _addMarker(LatLng(position.latitude, position.longitude), "Xuất phát");
    });
  }

  void _addMarker(LatLng position, String id) {
    setState(() {
      _markers.add(Marker(markerId: MarkerId(id), position: position, infoWindow: InfoWindow(title: id)));
    });
  }

  Future<void> _findRoute() async {
    if (_startController.text.isEmpty || _endController.text.isEmpty) return;
    
    List<String> start = _startController.text.split(',');
    List<String> end = _endController.text.split(',');
    
    String url = "https://router.project-osrm.org/route/v1/driving/"
                 "${start[1].trim()},${start[0].trim()};${end[1].trim()},${end[0].trim()}"
                 "?overview=full&geometries=polyline";

    final response = await http.get(Uri.parse(url));
    if (response.statusCode == 200) {
      Map<String, dynamic> data = jsonDecode(response.body);
      if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
        var route = data['routes'][0];
        setState(() {
          _routeInfo = "Khoảng cách: ${(route['distance']/1000).toStringAsFixed(1)}km - Thời gian: ${(route['duration']/60).round()}p";
          _polylines.clear();
          _polylines.add(Polyline(polylineId: PolylineId('route'), points: _decodePolyline(route['geometry']), color: Colors.blue, width: 5));
        });
      }
    }
  }

  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0, len = encoded.length, lat = 0, lng = 0;
    while (index < len) {
      int b, shift = 0, result = 0;
      do { b = encoded.codeUnitAt(index++) - 63; result |= (b & 0x1f) << shift; shift += 5; } while (b >= 0x20);
      lat += ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      shift = 0; result = 0;
      do { b = encoded.codeUnitAt(index++) - 63; result |= (b & 0x1f) << shift; shift += 5; } while (b >= 0x20);
      lng += ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Route Finder')),
      body: Column(
        children: [
          TextField(controller: _startController, decoration: InputDecoration(labelText: 'Xuất phát (lat, lng)')),
          TextField(controller: _endController, decoration: InputDecoration(labelText: 'Đích (lat, lng)')),
          Row(children: [
            ElevatedButton(onPressed: _findRoute, child: Text('Tìm đường')),
            ElevatedButton(onPressed: () async {
              Position pos = await Geolocator.getCurrentPosition();
              setState(() => _endController.text = "${pos.latitude}, ${pos.longitude}");
            }, child: Text('Đích là vị trí tôi')),
          ]),
          Text(_routeInfo, style: TextStyle(fontWeight: FontWeight.bold)),
          Expanded(child: GoogleMap(
            initialCameraPosition: _initialPosition,
            markers: _markers,
            polylines: _polylines,
            onTap: (latLng) {
              setState(() {
                _endController.text = "${latLng.latitude}, ${latLng.longitude}";
                _markers.removeWhere((m) => m.markerId.value == "Đích đến");
                _addMarker(latLng, "Đích đến");
              });
            },
            onMapCreated: (c) => _controller.complete(c),
          )),
        ],
      ),
    );
  }
}