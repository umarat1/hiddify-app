import 'package:hiddify/core/utils/preferences_utils.dart';

/// Persisted toggle for `МТС БС` proxy chain mode
/// (HTTP `192.168.192.192:80` detour -> auto-selected `anytls` / `vless` outbound).
final mtsBsEnabledProvider = PreferencesNotifier.create<bool, bool>('mts_bs_proxy_chain_enabled', false);
