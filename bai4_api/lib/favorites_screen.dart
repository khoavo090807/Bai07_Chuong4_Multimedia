import 'package:flutter/material.dart';
import 'database_helper.dart';

class FavoritesScreen extends StatefulWidget {
  final Function(FavoriteRoute) onRouteSelected;

  const FavoritesScreen({Key? key, required this.onRouteSelected}) : super(key: key);

  @override
  _FavoritesScreenState createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  List<FavoriteRoute> _routes = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadRoutes();
  }

  Future<void> _loadRoutes() async {
    setState(() => _isLoading = true);
    final routes = await DatabaseHelper.instance.getAllRoutes();
    setState(() {
      _routes = routes;
      _isLoading = false;
    });
  }

  Future<void> _deleteRoute(int id) async {
    await DatabaseHelper.instance.deleteRoute(id);
    _loadRoutes();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Đã xóa tuyến đường khỏi yêu thích'), backgroundColor: Colors.red),
    );
  }

  String _getVehicleIcon(String vehicleType) {
    switch (vehicleType) {
      case 'driving': return '🚗';
      case 'walking': return '🚶';
      case 'bike': return '🛵';
      default: return '🚗';
    }
  }

  String _getVehicleLabel(String vehicleType) {
    switch (vehicleType) {
      case 'driving': return 'Ô tô';
      case 'walking': return 'Đi bộ';
      case 'bike': return 'Xe máy';
      default: return 'Ô tô';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Tuyến đường yêu thích'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: _loadRoutes,
          ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : _routes.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.favorite_border, size: 80, color: Colors.grey),
                      SizedBox(height: 16),
                      Text(
                        'Chưa có tuyến đường yêu thích',
                        style: TextStyle(fontSize: 18, color: Colors.grey),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Tìm đường và nhấn ❤️ để lưu',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.all(8),
                  itemCount: _routes.length,
                  itemBuilder: (context, index) {
                    final route = _routes[index];
                    return Card(
                      margin: EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                      elevation: 3,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        contentPadding: EdgeInsets.all(12),
                        leading: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Center(
                            child: Text(
                              _getVehicleIcon(route.vehicleType),
                              style: TextStyle(fontSize: 24),
                            ),
                          ),
                        ),
                        title: Text(
                          route.name,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(Icons.trip_origin, size: 14, color: Colors.green),
                                SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    route.startAddress,
                                    style: TextStyle(fontSize: 12),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Icon(Icons.location_on, size: 14, color: Colors.red),
                                SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    route.endAddress,
                                    style: TextStyle(fontSize: 12),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 4),
                            Row(
                              children: [
                                _buildChip(_getVehicleLabel(route.vehicleType), Colors.blue),
                                SizedBox(width: 6),
                                _buildChip(route.distance, Colors.orange),
                                SizedBox(width: 6),
                                _buildChip(route.duration, Colors.green),
                              ],
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(Icons.navigation, color: Colors.blue),
                              onPressed: () {
                                widget.onRouteSelected(route);
                                Navigator.pop(context);
                              },
                              tooltip: 'Dùng tuyến này',
                            ),
                            IconButton(
                              icon: Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: () => _confirmDelete(route),
                              tooltip: 'Xóa',
                            ),
                          ],
                        ),
                        isThreeLine: true,
                      ),
                    );
                  },
                ),
    );
  }

  Widget _buildChip(String label, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600)),
    );
  }

  void _confirmDelete(FavoriteRoute route) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xóa tuyến đường?'),
        content: Text('Bạn có chắc muốn xóa "${route.name}" khỏi danh sách yêu thích?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Hủy')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _deleteRoute(route.id!);
            },
            child: Text('Xóa', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}