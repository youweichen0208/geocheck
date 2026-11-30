import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum DeviceNetworkType { wifi, cellular, ethernet, vpn, none, unknown }

abstract interface class NetworkConnectivity {
  Future<DeviceNetworkType> read();
}

final networkConnectivityProvider = Provider<NetworkConnectivity>(
  (ref) => ConnectivityPlusNetwork(),
);

final networkTypeProvider = FutureProvider<DeviceNetworkType>((ref) async {
  try {
    return await ref.watch(networkConnectivityProvider).read();
  } on Object {
    return DeviceNetworkType.unknown;
  }
});

final class ConnectivityPlusNetwork implements NetworkConnectivity {
  @override
  Future<DeviceNetworkType> read() async {
    final results = await Connectivity().checkConnectivity();
    if (results.contains(ConnectivityResult.wifi)) {
      return DeviceNetworkType.wifi;
    }
    if (results.contains(ConnectivityResult.mobile)) {
      return DeviceNetworkType.cellular;
    }
    if (results.contains(ConnectivityResult.ethernet)) {
      return DeviceNetworkType.ethernet;
    }
    if (results.contains(ConnectivityResult.vpn)) {
      return DeviceNetworkType.vpn;
    }
    if (results.contains(ConnectivityResult.none)) {
      return DeviceNetworkType.none;
    }
    return DeviceNetworkType.unknown;
  }
}

String networkTypeLabel(DeviceNetworkType type) => switch (type) {
  DeviceNetworkType.wifi => 'Wi-Fi',
  DeviceNetworkType.cellular => '蜂窝网络',
  DeviceNetworkType.ethernet => '有线网络',
  DeviceNetworkType.vpn => 'VPN',
  DeviceNetworkType.none => '无网络',
  DeviceNetworkType.unknown => '未知',
};
