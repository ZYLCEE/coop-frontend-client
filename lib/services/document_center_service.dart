import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/loan_document.dart';
import 'document_check_service.dart';

typedef DocumentRow = Map<String, dynamic>;

class DocumentCenterService {
  DocumentCenterService({SupabaseClient? client})
    : client = client ?? Supabase.instance.client;
  final SupabaseClient client;

  Future<List<DocumentRow>> _rows(
    String table,
    String columns, {
    String? owner,
  }) async {
    final rows = <DocumentRow>[];
    for (var offset = 0; ; offset += 500) {
      var query = client.from(table).select(columns);
      if (owner != null) query = query.eq('user_id', owner);
      final data = await query.order('id').range(offset, offset + 499);
      rows.addAll(data);
      if (data.length < 500) break;
    }
    return rows;
  }

  Future<
    ({
      List<DocumentRow> submissions,
      List<DocumentRow> shared,
      List<DocumentRow> corrections,
    })
  >
  load() async {
    final user = client.auth.currentUser;
    if (user == null) throw StateError('Sign in to view your documents.');
    // Supabase row and storage policies also enforce member ownership and audience.
    final results = await Future.wait([
      _rows(
        'loan_documents',
        'id,kind,storage_path,original_name,content_type,size_bytes,created_at,loan_applications(application_id,loan_type,status)',
        owner: user.id,
      ),
      _rows('loan_document_versions', '*'),
      _rows('loan_document_reviews', '*'),
      _rows(
        'shared_documents',
        'id,title,category,description,audience,storage_path,original_name,content_type,size_bytes,published_at,uploaded_by_name',
      ),
    ]);
    final corrections = List<DocumentRow>.from(
      await client.rpc('member_application_corrections') as List,
    );
    final roots = results[0];
    final returnedApplicationReferences = roots
        .where((root) {
          final application = root['loan_applications'] as Map?;
          final status = application?['status']?.toString().toLowerCase();
          return status == 'returned' || status == 'returned_for_requirements';
        })
        .map((root) {
          final application = root['loan_applications'] as Map?;
          return application?['application_id']?.toString();
        })
        .whereType<String>()
        .toSet();
    // The corrections RPC can contain an old return event after the loan has
    // advanced. Only show a correction action while the current application
    // status is still returned.
    corrections.removeWhere(
      (correction) => !returnedApplicationReferences.contains(
        correction['applicationId']?.toString(),
      ),
    );
    // The RPC returns affectedKinds; the screen's upload controls use
    // missingKinds. Normalize the response here so returned applications
    // actually show the requested upload actions.
    for (final correction in corrections) {
      correction['missingKinds'] ??= correction['affectedKinds'] ?? [];
    }
    for (final root in roots) {
      final versions =
          results[1].where((row) => row['document_id'] == root['id']).toList()
            ..sort(
              (a, b) => (b['version'] as num).compareTo(a['version'] as num),
            );
      final reviews =
          results[2].where((row) => row['document_id'] == root['id']).toList()
            ..sort(
              (a, b) => (b['created_at'] as String).compareTo(
                a['created_at'] as String,
              ),
            );
      root['versions'] = versions;
      root['reviews'] = reviews;
      root['latest'] = versions.isEmpty ? root : versions.first;
      final versionId = versions.isEmpty ? null : versions.first['id'];
      root['latest_version_id'] = versionId;
      root['review'] = reviews
          .where((row) => row['version_id'] == versionId)
          .firstOrNull;
    }
    roots.sort(
      (a, b) =>
          (b['created_at'] as String).compareTo(a['created_at'] as String),
    );
    final shared = results[3]
      ..sort(
        (a, b) => (b['published_at'] as String).compareTo(
          a['published_at'] as String,
        ),
      );
    return (submissions: roots, shared: shared, corrections: corrections);
  }

  Future<String> fileLink(String bucket, String path) =>
      client.storage.from(bucket).createSignedUrl(path, 300);

  Future<void> replace(DocumentRow root, SelectedLoanDocument file) async {
    final owner = client.auth.currentUser?.id;
    if (owner == null) throw StateError('Sign in before replacing a document.');
    final token = List.generate(
      16,
      (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final application = root['loan_applications'] as Map? ?? const {};
    final applicationReference = application['application_id'] as String?;
    if (applicationReference == null || applicationReference.isEmpty) {
      throw StateError('Refresh your documents and try the replacement again.');
    }
    // Keep the same owner/application folder layout as the original upload.
    // Storage ownership policies commonly validate both of these path parts.
    final path =
        '$owner/$applicationReference/replacement_$token.${file.extension}';
    await client.storage
        .from('loan-documents')
        .uploadBinary(
          path,
          file.bytes,
          fileOptions: FileOptions(
            contentType: file.contentType,
            upsert: false,
          ),
        );
    try {
      await client.rpc(
        'submit_document_replacement',
        params: {
          'p_document_id': root['id'],
          'p_expected_version_id': root['latest_version_id'],
          'p_storage_path': path,
          'p_name': file.name,
          'p_content_type': file.contentType,
          'p_size_bytes': file.bytes.length,
        },
      );
      DocumentCheckService.startAutomatedVerification(supabase: client);
    } catch (_) {
      // A lost response may follow a successful commit. Never remove a saved version.
      try {
        final saved = await client
            .from('loan_document_versions')
            .select('id')
            .eq('document_id', root['id'])
            .eq('storage_path', path)
            .maybeSingle();
        if (saved != null) return;
        await client.storage.from('loan-documents').remove([path]);
      } catch (_) {
        /* Submitted-file storage policies protect committed versions. */
      }
      rethrow;
    }
  }

  String requestId() {
    final bytes = List.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> resubmit(
    String applicationId,
    String request,
    String purpose,
  ) async {
    try {
      await client.rpc(
        'resubmit_returned_loan',
        params: {
          'p_application_id': applicationId,
          'p_request_id': request,
          'p_updates': {
            if (purpose.trim().isNotEmpty) 'purpose': purpose.trim(),
          },
        },
      );
      DocumentCheckService.startAutomatedVerification(supabase: client);
    } on PostgrestException catch (error) {
      throw StateError(error.message);
    }
  }

  Future<void> uploadMissing(
    String applicationId,
    SelectedLoanDocument file,
  ) async {
    final owner = client.auth.currentUser?.id;
    if (owner == null) throw StateError('Sign in before uploading a document.');
    final path =
        '$owner/$applicationId/${file.kind.name}_${requestId()}.${file.extension}';
    await client.storage
        .from('loan-documents')
        .uploadBinary(
          path,
          file.bytes,
          fileOptions: FileOptions(
            contentType: file.contentType,
            upsert: false,
          ),
        );
    try {
      await client.rpc(
        'submit_missing_application_document',
        params: {
          'p_application_id': applicationId,
          'p_kind': file.kind.name,
          'p_storage_path': path,
          'p_name': file.name,
          'p_content_type': file.contentType,
          'p_size_bytes': file.bytes.length,
        },
      );
      DocumentCheckService.startAutomatedVerification(supabase: client);
    } on PostgrestException catch (error) {
      throw StateError(error.message);
    }
  }
}
