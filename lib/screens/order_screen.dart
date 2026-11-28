import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../components/app_drawer.dart';
import '../utils/navigation_helper.dart';
import '../api/order_service.dart';
import '../api/marketplace_service.dart';
import '../components/toast.dart';
import '../state/auth_provider.dart';

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key});

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  bool _isMultiSelectMode = false;
  final Set<String> _selectedOrders = {};

  List<Map<String, dynamic>> _orders = [];
  bool _isLoading = true;
  String? _errorMessage;

  // Marketplace filter state
  List<Map<String, dynamic>> _marketplaces = [];
  String? _selectedMarketplaceId;
  String? _selectedMarketplaceName;

  @override
  void initState() {
    super.initState();
    _fetchMarketplaces();
    _fetchOrders();
  }

  Future<void> _fetchMarketplaces() async {
    try {
      final marketplaces = await MarketplaceService.getMarketplaces();
      setState(() {
        _marketplaces = marketplaces;
      });
      print('✅ Loaded ${marketplaces.length} marketplaces');
    } catch (e) {
      print('❌ Error loading marketplaces: $e');
      // Don't show error to user, filter will just be empty
    }
  }

  Future<void> _fetchOrders() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final orders = await OrderService.getOrders(
        marketplaceId: _selectedMarketplaceId,
      );

      // MAPPING SESUAI BACKEND
      final mappedOrders = orders.map((o) {
        return {
          'id': o['id'],
          'awbCode': o['awb_code'] ?? '-',
          'readAt': o['read_at'],
          'preparedAt': o['prepared_at'],
          'prepareDuration': o['prepare_duration'],
          'readyToShipAt': o['readytoship_at'],
          'readyToShipMarketplace': o['readytoship_marketplace'],
          'onlineStoreId': o['online_store_id'],
          'itemCount': o['item_count'] ?? 0,
          'uniqueItemCount': o['unique_item_count'] ?? 0,
          'status': o['status'] ?? '-',
          'totalWeight': o['total_weight'] ?? 0,
          'totalPrice': o['total_price'] ?? 0,
          'totalShipping': o['total_shipping'] ?? 0,
          'totalAmount': o['total_amount'] ?? 0,
          'preparistUserId': o['preparist_user_id'],
          'customerName': o['customer_name'] ?? '-',
          'customerPhone': o['customer_phone'] ?? '-',
          'customerAddress': o['customer_address'] ?? '-',
          'marketplaceId': o['marketplace_id'],
          'serviceType': o['service_type'],
          'serviceTypeLabel': o['service_type_label'],
          'courier': o['shipping_courier'],
        };
      }).toList();

      setState(() {
        _orders = mappedOrders;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = "Gagal memuat order: $e";
        _isLoading = false;
      });
      Toast.show(context, _errorMessage!);
    }
  }

  void _handleMenuSelection(String menu) {
    NavigationHelper.handleMenuSelection(context, menu, currentScreen: 'order');
  }

  void _showFilterDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Container(
              margin: EdgeInsets.only(top: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      "Filter Marketplace",
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Divider(),
            // Clear filter option
            ListTile(
              leading: Icon(
                _selectedMarketplaceId == null
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: _selectedMarketplaceId == null
                    ? Colors.blue.shade700
                    : Colors.grey,
              ),
              title: Text(
                "Semua Marketplace",
                style: TextStyle(
                  fontWeight: _selectedMarketplaceId == null
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              onTap: () {
                setState(() {
                  _selectedMarketplaceId = null;
                  _selectedMarketplaceName = null;
                });
                _fetchOrders();
                Navigator.pop(context);
              },
            ),
            Divider(),
            // Marketplace options
            ..._marketplaces.map((marketplace) {
              final id = marketplace['id'].toString();
              // Use 'code' field for display (TIKTOK, SHOPEE, LAZADA)
              final code = marketplace['code'] ?? 'Unknown';
              final name = marketplace['name'] ?? marketplace['alias'] ?? code;
              final isSelected = _selectedMarketplaceId == id;

              return ListTile(
                leading: Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: isSelected ? Colors.blue.shade700 : Colors.grey,
                ),
                title: Text(
                  code, // Display marketplace code (TIKTOK, SHOPEE, LAZADA)
                  style: TextStyle(
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                subtitle: Row(
                  children: [
                    Text(name, style: TextStyle(fontSize: 12)),
                    SizedBox(width: 10),
                    Text(id, style: TextStyle(fontSize: 12)),
                  ],
                ),
                onTap: () {
                  setState(() {
                    _selectedMarketplaceId = id;
                    _selectedMarketplaceName = code; // Store code for badge
                  });
                  _fetchOrders();
                  Navigator.pop(context);
                },
              );
            }).toList(),
            SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.blue.shade700,
        leading: Builder(
          builder: (context) => IconButton(
            icon: Icon(Icons.menu, color: Colors.white),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Text(
          "PREPARIST APP",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          if (_isMultiSelectMode)
            IconButton(
              onPressed: _selectedOrders.isNotEmpty
                  ? _assignMultipleOrders
                  : null,
              icon: Icon(Icons.person_add, color: Colors.white),
            ),
          if (_isMultiSelectMode)
            IconButton(
              onPressed: () {
                setState(() {
                  _isMultiSelectMode = false;
                  _selectedOrders.clear();
                });
              },
              icon: Icon(Icons.close, color: Colors.white),
            ),
        ],
      ),
      drawer: AppDrawer(onMenuSelected: _handleMenuSelection),
      body: Column(
        children: [
          _buildTopButtons(),
          Expanded(child: _buildContent()),
        ],
      ),
    );
  }

  Widget _buildTopButtons() {
    return Padding(
      padding: EdgeInsets.all(16),
      child: Row(
        children: [
          ElevatedButton.icon(
            onPressed: _showFilterDialog,
            icon: Icon(Icons.filter_list, color: Colors.white),
            label: Row(
              children: [
                Text("Filter", style: TextStyle(color: Colors.white)),
                if (_selectedMarketplaceId != null) ...[
                  SizedBox(width: 8),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _selectedMarketplaceName ?? '',
                      style: TextStyle(
                        color: Colors.blue.shade700,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _selectedMarketplaceId != null
                  ? Colors.orange.shade700
                  : Colors.blue.shade700,
            ),
          ),
          SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _isLoading ? null : _fetchOrders,
            icon: Icon(Icons.refresh, color: Colors.white),
            label: Text("Refresh", style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text("Memuat order..."),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 50, color: Colors.red),
            SizedBox(height: 12),
            Text(_errorMessage!, textAlign: TextAlign.center),
            SizedBox(height: 12),
            ElevatedButton(onPressed: _fetchOrders, child: Text("Coba Lagi")),
          ],
        ),
      );
    }

    if (_orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inbox, size: 50, color: Colors.grey),
            SizedBox(height: 12),
            Text("Tidak ada order"),
            ElevatedButton(onPressed: _fetchOrders, child: Text("Refresh")),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _fetchOrders,
      child: ListView.builder(
        padding: EdgeInsets.symmetric(horizontal: 16),
        itemCount: _orders.length,
        itemBuilder: (context, i) => _buildOrderCard(_orders[i]),
      ),
    );
  }
  Widget _buildOrderCard(Map<String, dynamic> order) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final currentUserId = auth.userId;

    final id = order['id']?.toString() ?? '';
    final preparistId = order['preparistUserId']?.toString();
    final isAssignedToMe = preparistId != null && preparistId == currentUserId;
    final isAssignedToOther = preparistId != null && preparistId != currentUserId;
    final isSelected = _selectedOrders.contains(id);

    return Container(
      margin: EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: isSelected
            ? Border.all(color: Colors.blue.shade700, width: 3)
            : (isAssignedToMe || isAssignedToOther)
            ? Border.all(color: isAssignedToMe ? Colors.blue.shade700 : Colors.orange.shade700, width: 2)
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 4,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: InkWell(
        onTap: () {
          if (_isMultiSelectMode) {
            setState(() {
              isSelected ? _selectedOrders.remove(id) : _selectedOrders.add(id);
            });
          } else {
            _showOrderDetail(order);
          }
        },
        onLongPress: () {
          setState(() {
            _isMultiSelectMode = true;
            _selectedOrders.add(id);
          });
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Name
              Row(
                children: [
                  if (_isMultiSelectMode)
                    Padding(
                      padding: EdgeInsets.only(right: 12),
                      child: Icon(
                        isSelected
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                        color: isSelected ? Colors.blue.shade700 : Colors.grey,
                      ),
                    ),
                  Expanded(
                    child: Text(
                      order['customerName'] ?? '-',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (preparistId != null)
                    _badge(
                      isAssignedToMe ? "DITANGAN SAYA" : "DIAMBIL ORANG",
                      isAssignedToMe ? Colors.blue.shade700 : Colors.orange.shade700,
                    ),
                ],
              ),
              SizedBox(height: 12),

              if (order['serviceType'] != null || order['courier'] != null) ...[
                _shippingRow(order),
                SizedBox(height: 8),
              ],

              _iconText(Icons.store, order['marketplaceId']),
              SizedBox(height: 8),

              _iconText(Icons.location_on, order['customerAddress']),
              SizedBox(height: 8),

              _iconText(Icons.receipt, "AWB: ${order['awbCode']}"),
              SizedBox(height: 8),

              _iconText(
                Icons.shopping_bag,
                "Items: ${order['itemCount']} (${order['uniqueItemCount']} unik)",
              ),
              SizedBox(height: 8),

              _iconText(Icons.info, "Status: ${order['status']}"),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconText(IconData icon, String? text) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.grey[600]),
        SizedBox(width: 8),
        Expanded(
          child: Text(text ?? '-', style: TextStyle(color: Colors.grey[700])),
        ),
      ],
    );
  }

  /// Tipe pesanan (Instant / Same Day ditonjolkan) dan kurir.
  Widget _shippingRow(Map<String, dynamic> order) {
    final type = order['serviceType'];
    final color = type == 'instant'
        ? Colors.red.shade700
        : type == 'sameday'
            ? Colors.orange.shade800
            : Colors.blueGrey;
    return Row(
      children: [
        if (order['serviceTypeLabel'] != null) ...[
          _badge(order['serviceTypeLabel'].toString().toUpperCase(), color),
          SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            order['courier']?.toString() ?? '',
            style: TextStyle(color: Colors.grey[800], fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(color: Colors.white, fontSize: 10)),
    );
  }

  void _showOrderDetail(Map<String, dynamic> order) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final currentUserId = auth.userId;
    final preparistId = order['preparistUserId']?.toString();
    final isAssignedToMe = preparistId != null && preparistId == currentUserId;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _buildDetailSheet(order, isAssignedToMe),
    );
  }

  Widget _buildDetailSheet(Map<String, dynamic> order, bool isMe) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Container(
            margin: EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "Detail Order",
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close),
                ),
              ],
            ),
          ),
          Divider(),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: Column(
                children: [_detailCard(order), SizedBox(height: 20)],
              ),
            ),
          ),
          _actionButtons(order['id'], isMe),
        ],
      ),
    );
  }

  Widget _detailCard(Map<String, dynamic> o) {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            (o['customerName'] ?? '-').toString(),
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 8),
          if (o['serviceType'] != null || o['courier'] != null) ...[
            _shippingRow(o),
            SizedBox(height: 8),
          ],
          _iconText(Icons.location_on, o['customerAddress']),
          SizedBox(height: 8),
          _iconText(Icons.phone, o['customerPhone']),
          SizedBox(height: 8),
          _iconText(Icons.receipt, "AWB: ${o['awbCode']}"),
          SizedBox(height: 8),
          _iconText(
            Icons.shopping_bag,
            "Items: ${o['itemCount']} (${o['uniqueItemCount']} unik)",
          ),
          SizedBox(height: 8),
          _iconText(Icons.info, "Status: ${o['status']?.toString() ?? '-'}"),
        ],
      ),
    );
  }

  Widget _actionButtons(String id, bool isMe) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 32),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey[200]!)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: () {},
                child: Text("PRINT"),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[300],
                ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: () {
                  isMe ? _unassignOrder(id) : _assignOrder(id);
                  Navigator.pop(context);
                },
                child: Text(
                  isMe ? "LEMPAR ORDERAN" : "AMBIL ORDERAN",
                  style: TextStyle(color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isMe
                      ? Colors.orange.shade700
                      : Colors.blue.shade700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _assignOrder(String orderId) async {
    try {
      final res = await OrderService.assignOrder(orderId);
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Order berhasil di-assign"),
            backgroundColor: Colors.green,
          ),
        );
        _fetchOrders();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? "Gagal assign"),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _unassignOrder(String orderId) async {
    try {
      final res = await OrderService.unassignOrder(orderId);
      if (res['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Order dilepas"),
            backgroundColor: Colors.orange,
          ),
        );
        _fetchOrders();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res['message'] ?? "Gagal unassign"),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _assignMultipleOrders() async {
    final selectedIds = _selectedOrders.toList();
    if (selectedIds.isEmpty) return;

    int successCount = 0;
    for (var id in selectedIds) {
      try {
        final res = await OrderService.assignOrder(id);
        if (res['success'] == true) successCount++;
      } catch (e) {}
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("$successCount order berhasil di-assign"),
        backgroundColor: Colors.green,
      ),
    );

    setState(() {
      _selectedOrders.clear();
      _isMultiSelectMode = false;
    });
    _fetchOrders();
  }
}
