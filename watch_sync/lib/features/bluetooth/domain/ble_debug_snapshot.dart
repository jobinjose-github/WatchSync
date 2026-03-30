import 'ble_device_model.dart';

class BleDebugSnapshot {
  const BleDebugSnapshot({
    required this.sessionId,
    required this.connectionStatus,
    required this.fee2Subscribed,
    required this.fee3Subscribed,
    required this.ancsNotificationSourceSubscribed,
    required this.ancsDataSourceSubscribed,
    required this.parseErrorCount,
    required this.receivedCountFee2,
    required this.receivedCountFee3,
    required this.ancsNotificationsReceived,
    required this.ancsParseFailures,
    required this.ancsControlPointWrites,
    required this.ancsDataFragments,
    required this.reconnectCount,
    this.mtu,
    this.lastFee2ReceivedAt,
    this.lastFee3ReceivedAt,
    this.lastAncsNotificationAt,
    this.lastAncsDataAt,
    this.lastRawFee2,
    this.lastError,
    this.lastDisconnectReason,
  });

  factory BleDebugSnapshot.initial() {
    return const BleDebugSnapshot(
      sessionId: 0,
      connectionStatus: BleConnectionStatus.disconnected,
      fee2Subscribed: false,
      fee3Subscribed: false,
      ancsNotificationSourceSubscribed: false,
      ancsDataSourceSubscribed: false,
      parseErrorCount: 0,
      receivedCountFee2: 0,
      receivedCountFee3: 0,
      ancsNotificationsReceived: 0,
      ancsParseFailures: 0,
      ancsControlPointWrites: 0,
      ancsDataFragments: 0,
      reconnectCount: 0,
    );
  }

  final int sessionId;
  final BleConnectionStatus connectionStatus;
  final int? mtu;
  final bool fee2Subscribed;
  final bool fee3Subscribed;
  final bool ancsNotificationSourceSubscribed;
  final bool ancsDataSourceSubscribed;
  final DateTime? lastFee2ReceivedAt;
  final DateTime? lastFee3ReceivedAt;
  final DateTime? lastAncsNotificationAt;
  final DateTime? lastAncsDataAt;
  final String? lastRawFee2;
  final int parseErrorCount;
  final int receivedCountFee2;
  final int receivedCountFee3;
  final int ancsNotificationsReceived;
  final int ancsParseFailures;
  final int ancsControlPointWrites;
  final int ancsDataFragments;
  final int reconnectCount;
  final String? lastError;
  final String? lastDisconnectReason;
}