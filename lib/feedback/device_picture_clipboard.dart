import 'package:ethan_sync/ethan_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The pictures on this Mac's or iPhone's clipboard, read by the Runner's
/// `PictureClipboard`.
class const DevicePictureClipboard() implements PictureClipboard {
  static const _channel = MethodChannel('workbench/picture_clipboard');

  @override
  bool get readsWithoutAsking => defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Future<int?> pictureCopy() => _channel.invokeMethod<int>('pictureCopy');

  @override
  Future<Uint8List?> readPicture() =>
      _channel.invokeMethod<Uint8List>('readPicture');
}
