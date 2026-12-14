/// The question the sign-in form asks its server by itself (issue #347).
library;

import 'package:http/http.dart' as http;

/// Whether [request] is the sign-in form asking which ways its server offers:
/// `?type=auth` without a token.
bool isWaysQuestion(http.BaseRequest request) =>
    request.url.queryParameters["type"] == "auth" &&
    !request.headers.containsKey("Authorization");
