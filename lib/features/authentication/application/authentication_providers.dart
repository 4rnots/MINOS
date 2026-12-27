import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../data/frappe_auth_api.dart';
import 'authentication_controller.dart';
import 'authentication_state.dart';

/// [FrappeAuthApi] bound to the shared client.
///
/// It is deliberately **not** given the session store: the API validates a
/// login and returns a credential, and `AuthenticationController` installs it.
/// An API that cannot see the store cannot create a session behind the
/// controller's back.
final Provider<FrappeAuthApi> frappeAuthApiProvider =
    Provider<FrappeAuthApi>((Ref ref) {
  return FrappeAuthApi(dio: ref.watch(dioProvider));
});

/// The authentication state machine used by the UI.
final NotifierProvider<AuthenticationController, AuthenticationState>
    authenticationControllerProvider =
    NotifierProvider<AuthenticationController, AuthenticationState>(
  AuthenticationController.new,
);
