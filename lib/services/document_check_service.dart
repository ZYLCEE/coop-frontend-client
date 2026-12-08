import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/loan_document.dart';

enum DocumentCheckStatus { checking, verified, rejected, unavailable }

class DocumentCheckResult {
  const DocumentCheckResult(this.status, {this.message});
  const DocumentCheckResult.checking() : this(DocumentCheckStatus.checking);

  final DocumentCheckStatus status;

  /// Why a file was rejected, or why the check could not run.
  final String? message;

  bool get passed => status == DocumentCheckStatus.verified;
}

/// Results are kept with the selected file itself, so they survive moving
/// between application steps without re-checking.
final documentCheckResults = Expando<DocumentCheckResult>('documentCheck');

/// Confirms a selected file is the required kind of document before the
/// member can continue. Files are read with OCR by the cooperative's server
/// and are not stored there; submitted files are checked again after upload.
class DocumentCheckService {
  DocumentCheckService({
    http.Client? client,
    SupabaseClient? supabase,
    String? baseUrl,
  }) : _client = client ?? http.Client(),
       _supabase = supabase,
       _baseUrl = baseUrl;

  final http.Client _client;
  final SupabaseClient? _supabase;
  final String? _baseUrl;

  /// The checker runs on the admin server. Override with DOCUMENT_CHECK_URL
  /// in .env when the admin server is not on this computer.
  static String get configuredBaseUrl {
    final value = dotenv.isInitialized
        ? dotenv.env['DOCUMENT_CHECK_URL']?.trim()
        : null;
    return value == null || value.isEmpty ? 'http://localhost:3000' : value;
  }

  /// Asks the admin server to check newly submitted documents now and, when
  /// all are verified, forward the application to CRECOM. It does not wait
  /// for the result and never fails the member's action; the admin server
  /// also runs this when staff open Loan Applications and once a day.
  static void startAutomatedVerification({SupabaseClient? supabase}) {
    try {
      final token = (supabase ?? Supabase.instance.client)
          .auth
          .currentSession
          ?.accessToken;
      if (token == null) return;
      http
          .post(
            Uri.parse('$configuredBaseUrl/api/automation/run'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(minutes: 5))
          .then((_) {}, onError: (_) {});
    } catch (_) {
      // Verification still runs from the admin side.
    }
  }

  static const _checkedKinds = {
    LoanDocumentKind.validId: 'validId',
    LoanDocumentKind.payslip: 'payslip',
    LoanDocumentKind.employerCertification: 'employerCertification',
    LoanDocumentKind.collateral: 'collateral',
    LoanDocumentKind.coMakerId: 'coMakerId',
  };

  static bool isChecked(LoanDocumentKind kind) =>
      _checkedKinds.containsKey(kind);

  /// Checks [document] against [kind] (defaults to the document's own kind)
  /// and stores the result in [documentCheckResults].
  Future<DocumentCheckResult> check(
    SelectedLoanDocument document, {
    LoanDocumentKind? kind,
  }) async {
    final requirement = _checkedKinds[kind ?? document.kind];
    if (requirement == null) {
      return documentCheckResults[document] = const DocumentCheckResult(
        DocumentCheckStatus.verified,
      );
    }
    documentCheckResults[document] = const DocumentCheckResult.checking();
    final result = await _request(document, requirement);
    documentCheckResults[document] = result;
    return result;
  }

  Future<DocumentCheckResult> _request(
    SelectedLoanDocument document,
    String requirement,
  ) async {
    final token = (_supabase ?? Supabase.instance.client)
        .auth
        .currentSession
        ?.accessToken;
    if (token == null) {
      return const DocumentCheckResult(
        DocumentCheckStatus.unavailable,
        message: 'Sign in again to check this document.',
      );
    }
    try {
      final request =
          http.MultipartRequest(
              'POST',
              Uri.parse(
                '${_baseUrl ?? configuredBaseUrl}/api/member/document-check',
              ),
            )
            ..headers['Authorization'] = 'Bearer $token'
            ..fields['kind'] = requirement
            ..files.add(
              http.MultipartFile.fromBytes(
                'file',
                document.bytes,
                filename: document.name,
                contentType: MediaType.parse(document.contentType),
              ),
            );
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 120)),
      );
      final body = jsonDecode(response.body);
      if (response.statusCode == 200 && body is Map) {
        return body['outcome'] == 'verified'
            ? const DocumentCheckResult(DocumentCheckStatus.verified)
            : DocumentCheckResult(
                DocumentCheckStatus.rejected,
                message:
                    body['reason']?.toString() ??
                    'This file does not match the requirement.',
              );
      }
      return DocumentCheckResult(
        DocumentCheckStatus.unavailable,
        message: body is Map && body['error'] != null
            ? body['error'].toString()
            : 'The document could not be checked right now.',
      );
    } catch (_) {
      return const DocumentCheckResult(
        DocumentCheckStatus.unavailable,
        message:
            'The document checker could not be reached. Check your connection and try again.',
      );
    }
  }
}
