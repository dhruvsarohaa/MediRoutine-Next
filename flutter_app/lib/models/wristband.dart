import 'medicine.dart';

/// `struct SmartWristbandDevice` (Models.swift:601-622). Every device in the app is a simulated
/// demo device: no Bluetooth, WatchConnectivity or HealthKit is used, in Swift or here.
class SmartWristbandDevice {
  SmartWristbandDevice({
    String? id,
    required this.name,
    required this.brand,
    required this.model,
    required this.isConnected,
    required this.batteryLevel,
    required this.rssi,
    required this.firmwareVersion,
    required this.lastSyncDate,
    this.isVibrateOnMedicineEnabled = true,
    this.isContinuousTelemetryEnabled = true,
    this.isFallDetectionEnabled = true,
    required this.liveHeartRate,
    required this.liveSpO2,
    required this.liveTemperature,
    required this.dailySteps,
    required this.activeCalories,
    required this.sleepHours,
  }) : id = id ?? newId();

  final String id;
  String name;
  String brand;
  String model;
  bool isConnected;
  int batteryLevel;
  int rssi;
  String firmwareVersion;
  DateTime lastSyncDate;
  bool isVibrateOnMedicineEnabled;
  bool isContinuousTelemetryEnabled;
  bool isFallDetectionEnabled;
  double liveHeartRate;
  double liveSpO2;
  double liveTemperature;
  int dailySteps;
  int activeCalories;
  double sleepHours;

  /// `brand` or `name` contains "Apple" (case-insensitive), `localizedCaseInsensitiveContains`.
  bool get isAppleWatch =>
      brand.toLowerCase().contains('apple') ||
      name.toLowerCase().contains('apple watch');

  /// Swift structs are values: connecting a device copies it.
  SmartWristbandDevice copy() => SmartWristbandDevice(
    id: id,
    name: name,
    brand: brand,
    model: model,
    isConnected: isConnected,
    batteryLevel: batteryLevel,
    rssi: rssi,
    firmwareVersion: firmwareVersion,
    lastSyncDate: lastSyncDate,
    isVibrateOnMedicineEnabled: isVibrateOnMedicineEnabled,
    isContinuousTelemetryEnabled: isContinuousTelemetryEnabled,
    isFallDetectionEnabled: isFallDetectionEnabled,
    liveHeartRate: liveHeartRate,
    liveSpO2: liveSpO2,
    liveTemperature: liveTemperature,
    dailySteps: dailySteps,
    activeCalories: activeCalories,
    sleepHours: sleepHours,
  );
}

/// The connected device and the "other wearables" list from `DataStore.swift:95-120`.
({SmartWristbandDevice connected, List<SmartWristbandDevice> available})
seedWristbands(DateTime now) {
  Duration ago(int seconds) => Duration(seconds: seconds);
  return (
    connected: SmartWristbandDevice(
      name: 'Apple Watch Series 10',
      brand: 'Apple',
      model: 'watchOS 11 • WatchConnectivity',
      isConnected: true,
      batteryLevel: 92,
      rssi: -48,
      firmwareVersion: 'watchOS 11.2',
      lastSyncDate: now,
      liveHeartRate: 72,
      liveSpO2: 98.6,
      liveTemperature: 36.6,
      dailySteps: 8420,
      activeCalories: 440,
      sleepHours: 7.5,
    ),
    available: [
      SmartWristbandDevice(
        name: 'Apple Watch Ultra 2',
        brand: 'Apple',
        model: 'watchOS 11 • Cellular',
        isConnected: false,
        batteryLevel: 82,
        rssi: -54,
        firmwareVersion: 'watchOS 11.2',
        lastSyncDate: now.subtract(ago(1800)),
        liveHeartRate: 75,
        liveSpO2: 99.0,
        liveTemperature: 36.5,
        dailySteps: 9820,
        activeCalories: 520,
        sleepHours: 7.8,
      ),
      SmartWristbandDevice(
        name: 'MediBand Pro X1',
        brand: 'MediRoutine Optical',
        model: 'Bio-Sense BLE 5.3',
        isConnected: false,
        batteryLevel: 88,
        rssi: -58,
        firmwareVersion: 'v3.4.1-PRO',
        lastSyncDate: now.subtract(ago(3600)),
        liveHeartRate: 74,
        liveSpO2: 98.4,
        liveTemperature: 36.6,
        dailySteps: 8240,
        activeCalories: 430,
        sleepHours: 7.4,
      ),
      SmartWristbandDevice(
        name: 'Noise ColorFit Pro 5',
        brand: 'Noise',
        model: 'Pulse PPG',
        isConnected: false,
        batteryLevel: 94,
        rssi: -70,
        firmwareVersion: 'v2.1.0',
        lastSyncDate: now.subtract(ago(7200)),
        isContinuousTelemetryEnabled: false,
        isFallDetectionEnabled: false,
        liveHeartRate: 72,
        liveSpO2: 97.8,
        liveTemperature: 36.4,
        dailySteps: 6120,
        activeCalories: 320,
        sleepHours: 6.8,
      ),
      SmartWristbandDevice(
        name: 'Boat Wave Sigma 3',
        brand: 'Boat',
        model: 'BioSensor',
        isConnected: false,
        batteryLevel: 65,
        rssi: -75,
        firmwareVersion: 'v1.8.4',
        lastSyncDate: now.subtract(ago(14400)),
        isContinuousTelemetryEnabled: false,
        isFallDetectionEnabled: false,
        liveHeartRate: 75,
        liveSpO2: 98.2,
        liveTemperature: 36.7,
        dailySteps: 5430,
        activeCalories: 280,
        sleepHours: 7.0,
      ),
    ],
  );
}
