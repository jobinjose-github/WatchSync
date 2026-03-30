import 'package:flutter_blue_plus/flutter_blue_plus.dart';

enum BleConnectionStatus { disconnected, scanning, connecting, connected }

class BleDeviceModel {
  const BleDeviceModel({
    required this.device,
    required this.rssi,
    required this.advName,
    this.status = BleConnectionStatus.disconnected,
  });

  final BluetoothDevice device;
  final int rssi;
  final String advName;
  final BleConnectionStatus status;

  String get remoteId => device.remoteId.str;

  String get displayName => advName.isNotEmpty
      ? advName
      : device.platformName.isNotEmpty
      ? device.platformName
      : remoteId;

  BleDeviceModel copyWith({
    BluetoothDevice? device,
    int? rssi,
    String? advName,
    BleConnectionStatus? status,
  }) {
    return BleDeviceModel(
      device: device ?? this.device,
      rssi: rssi ?? this.rssi,
      advName: advName ?? this.advName,
      status: status ?? this.status,
    );
  }
}
