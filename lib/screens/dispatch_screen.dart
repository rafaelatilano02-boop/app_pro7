import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import '../widgets/common.dart';

/// Guías de remisión remitente: listado, envío a SUNAT y creación.
class DispatchScreen extends StatefulWidget {
  const DispatchScreen({super.key});

  @override
  State<DispatchScreen> createState() => _DispatchScreenState();
}

class _DispatchScreenState extends State<DispatchScreen> {
  List _records = [];
  bool _loading = true;
  String _query = '';
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await ApiService.getDispatches(input: _query);
    if (!mounted) return;
    setState(() {
      _records = list;
      _loading = false;
    });
  }

  Future<void> _newDispatch() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const DispatchFormScreen()),
    );
    if (created == true) _load();
  }

  Future<void> _run(
    Map row,
    Future<Map> Function(String externalId) action,
    String okMessage,
  ) async {
    final ext = '${row['external_id'] ?? ''}';
    if (ext.isEmpty) {
      showSnack(context, 'La guía no tiene código externo', error: true);
      return;
    }
    setState(() => _busy.add(ext));
    final res = await action(ext);
    if (!mounted) return;
    setState(() => _busy.remove(ext));
    final ok = res['success'] == true;
    showSnack(
      context,
      ok ? '${res['message'] ?? okMessage}' : '${res['message'] ?? 'Error'}',
      error: !ok,
    );
    _load();
  }

  Future<void> _openPdf(Map row) async {
    final url = '${row['download_external_pdf'] ?? ''}';
    if (url.isEmpty || url == 'null') {
      showSnack(context, 'La guía aún no tiene PDF', error: true);
      return;
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Color _stateColor(String id) {
    switch (id) {
      case '05':
        return Colors.green;
      case '03':
        return Colors.orange;
      case '09':
      case '11':
        return Colors.red;
      default:
        return Colors.blueGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Guías de remisión')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newDispatch,
        icon: const Icon(Icons.add),
        label: const Text('Nueva guía'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SearchField(
              hint: 'Buscar por serie o número',
              onSearch: (v) {
                _query = v;
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _records.isEmpty
                ? const EmptyState(
                    icon: Icons.local_shipping_outlined,
                    message: 'No hay guías de remisión',
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                      itemCount: _records.length,
                      itemBuilder: (_, i) {
                        final r = _records[i];
                        if (r is! Map) return const SizedBox.shrink();
                        final ext = '${r['external_id'] ?? ''}';
                        final state = '${r['state_type_id'] ?? ''}';
                        final busy = _busy.contains(ext);
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${r['number'] ?? ''}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _stateColor(
                                          state,
                                        ).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${r['state_type_description'] ?? ''}',
                                        style: TextStyle(
                                          color: _stateColor(state),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${r['customer_name'] ?? r['receiver_name'] ?? ''}',
                                ),
                                Text(
                                  'Emisión ${r['date_of_issue'] ?? ''}  ·  '
                                  'Traslado ${r['date_of_shipping'] ?? ''}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () => _openPdf(r),
                                      icon: const Icon(
                                        Icons.picture_as_pdf,
                                        size: 18,
                                      ),
                                      label: const Text('PDF'),
                                    ),
                                    if (state == '01')
                                      FilledButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _run(
                                                r,
                                                ApiService.sendDispatch,
                                                'Guía enviada a SUNAT',
                                              ),
                                        icon: const Icon(Icons.send, size: 18),
                                        label: Text(
                                          busy ? 'Enviando...' : 'Enviar a SUNAT',
                                        ),
                                      ),
                                    if (state == '03')
                                      FilledButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _run(
                                                r,
                                                ApiService.dispatchStatusTicket,
                                                'Estado actualizado',
                                              ),
                                        icon: const Icon(
                                          Icons.sync,
                                          size: 18,
                                        ),
                                        label: Text(
                                          busy ? 'Consultando...' : 'Consultar estado',
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Formulario ─────────────────────────────

class DispatchFormScreen extends StatefulWidget {
  const DispatchFormScreen({super.key});

  @override
  State<DispatchFormScreen> createState() => _DispatchFormScreenState();
}

class _DispatchFormScreenState extends State<DispatchFormScreen> {
  bool _loading = true;
  bool _saving = false;

  List _series = [];
  List _reasons = [];
  List _modes = [];
  List _transports = [];
  List _drivers = [];

  String? _serie;
  String? _reason;
  String _mode = '02'; // 01 público, 02 privado
  DateTime _shipDate = DateTime.now();

  Map? _customer;
  final List<Map> _items = [];

  final _weight = TextEditingController(text: '1');
  final _packages = TextEditingController(text: '1');
  final _notes = TextEditingController();

  final _originUbigeo = TextEditingController();
  final _originAddress = TextEditingController();
  final _destUbigeo = TextEditingController();
  final _destAddress = TextEditingController();

  // Transporte público (01)
  final _carrierRuc = TextEditingController();
  final _carrierName = TextEditingController();
  final _carrierMtc = TextEditingController();

  // Transporte privado (02)
  final _plate = TextEditingController();
  final _vehModel = TextEditingController();
  final _vehBrand = TextEditingController();
  final _vehTuc = TextEditingController();
  final _drvDoc = TextEditingController();
  final _drvName = TextEditingController();
  final _drvLicense = TextEditingController();
  final _drvPhone = TextEditingController();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in [
      _weight, _packages, _notes, _originUbigeo, _originAddress, _destUbigeo,
      _destAddress, _carrierRuc, _carrierName, _carrierMtc, _plate, _vehModel,
      _vehBrand, _vehTuc, _drvDoc, _drvName, _drvLicense, _drvPhone,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    final results = await Future.wait([
      ApiService.getDispatchSeries(),
      ApiService.getDispatchTables(),
      ApiService.getCompanyInfo(refresh: false),
    ]);
    if (!mounted) return;
    final series = results[0] as List;
    final tables = results[1] as Map;
    final company = results[2] as Map;
    List list(String k) => tables[k] is List ? tables[k] as List : const [];
    setState(() {
      _series = series;
      _reasons = list('transferReasonTypes');
      _modes = list('transportModeTypes');
      _transports = list('transports');
      _drivers = list('drivers');
      if (series.isNotEmpty) {
        final def = series.firstWhere(
          (s) => s is Map && s['is_default'] == true,
          orElse: () => series.first,
        );
        _serie = '${def['number']}';
      }
      final r = _reasons.firstWhere(
        (e) => e is Map && '${e['id']}' == '01',
        orElse: () => _reasons.isNotEmpty ? _reasons.first : null,
      );
      if (r is Map) _reason = '${r['id']}';
      if (_modes.isNotEmpty &&
          !_modes.any((m) => m is Map && '${m['id']}' == _mode)) {
        _mode = '${(_modes.first as Map)['id']}';
      }
      _originAddress.text = '${company['address'] ?? ''}';
      _loading = false;
    });
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  List<String> _ubigeoList(String u) =>
      [u.substring(0, 2), u.substring(0, 4), u];

  Future<void> _pickCustomer() async {
    final picked = await showDialog<Map>(
      context: context,
      builder: (_) => const _CustomerPicker(),
    );
    if (picked != null) {
      setState(() {
        _customer = picked;
        if (_destAddress.text.trim().isEmpty) {
          _destAddress.text = '${picked['address'] ?? ''}'.replaceAll('-', '');
        }
        final d = '${picked['district_id'] ?? ''}';
        if (_destUbigeo.text.isEmpty && d.length == 6) _destUbigeo.text = d;
      });
    }
  }

  Future<void> _addItem() async {
    final picked = await showDialog<Map>(
      context: context,
      builder: (_) => const _ItemPicker(),
    );
    if (picked != null) {
      setState(() {
        final i = _items.indexWhere((e) => '${e['id']}' == '${picked['id']}');
        if (i >= 0) {
          _items[i]['qty'] = (_items[i]['qty'] as double) + 1;
        } else {
          _items.add({...picked, 'qty': 1.0});
        }
      });
    }
  }

  void _fillVehicle(Map v) {
    setState(() {
      _plate.text = '${v['plate_number'] ?? ''}';
      _vehModel.text = '${v['model'] ?? ''}';
      _vehBrand.text = '${v['brand'] ?? ''}';
      _vehTuc.text = '${v['tuc'] ?? ''}';
    });
  }

  void _fillDriver(Map d) {
    setState(() {
      _drvDoc.text = '${d['number'] ?? ''}';
      _drvName.text = '${d['name'] ?? ''}';
      _drvLicense.text = '${d['license'] ?? ''}';
      _drvPhone.text = '${d['telephone'] ?? ''}';
    });
  }

  String? _validate() {
    if (_serie == null) return 'No hay una serie de guía configurada';
    if (_customer == null) return 'Elige el destinatario';
    if (_reason == null) return 'Elige el motivo de traslado';
    if (_items.isEmpty) return 'Agrega al menos un producto';
    if ((double.tryParse(_weight.text) ?? 0) <= 0) return 'Ingresa el peso total';
    if (_originUbigeo.text.trim().length != 6 ||
        _originAddress.text.trim().isEmpty) {
      return 'Completa el punto de partida (ubigeo de 6 dígitos y dirección)';
    }
    if (_destUbigeo.text.trim().length != 6 ||
        _destAddress.text.trim().isEmpty) {
      return 'Completa el punto de llegada (ubigeo de 6 dígitos y dirección)';
    }
    if (_mode == '01') {
      if (_carrierRuc.text.trim().length != 11 ||
          _carrierName.text.trim().isEmpty) {
        return 'Completa el RUC y nombre del transportista';
      }
    } else {
      if (_plate.text.trim().isEmpty) return 'Ingresa la placa del vehículo';
      if (_drvDoc.text.trim().isEmpty || _drvName.text.trim().isEmpty) {
        return 'Completa los datos del chofer';
      }
      if (_drvLicense.text.trim().isEmpty) return 'Ingresa la licencia del chofer';
    }
    return null;
  }

  Map _buildPayload() {
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    final c = _customer!;
    final custDistrict = '${c['district_id'] ?? ''}';
    final reasonRow = _reasons.firstWhere(
      (e) => e is Map && '${e['id']}' == _reason,
      orElse: () => null,
    );
    final payload = <String, dynamic>{
      'serie_documento': _serie,
      'numero_documento': '#',
      'fecha_de_emision': _fmt(now),
      'hora_de_emision': time,
      'codigo_tipo_documento': '09',
      'datos_del_emisor': {'codigo_del_domicilio_fiscal': '0000'},
      'datos_del_cliente_o_receptor': {
        'codigo_tipo_documento_identidad':
            '${c['identity_document_type_id'] ?? '1'}',
        'numero_documento': '${c['number'] ?? ''}',
        'apellidos_y_nombres_o_razon_social': '${c['name'] ?? ''}',
        'codigo_pais': 'PE',
        'ubigeo': custDistrict.length == 6 ? custDistrict : '150101',
        'direccion': '${c['address'] ?? '-'}',
        'correo_electronico': '${c['email'] ?? ''}',
        'telefono': '${c['telephone'] ?? ''}',
      },
      'observaciones': _notes.text.trim(),
      'codigo_modo_transporte': _mode,
      'codigo_motivo_traslado': _reason,
      'descripcion_motivo_traslado': reasonRow is Map
          ? '${reasonRow['description']}'
          : '',
      'fecha_de_traslado': _fmt(_shipDate),
      'indicador_de_transbordo': false,
      'unidad_peso_total': 'KGM',
      'peso_total': double.tryParse(_weight.text) ?? 1,
      'numero_de_bultos': int.tryParse(_packages.text) ?? 1,
      'direccion_partida': {
        'ubigeo': _ubigeoList(_originUbigeo.text.trim()),
        'direccion': _originAddress.text.trim(),
        'codigo_del_domicilio_fiscal': '0000',
      },
      'direccion_llegada': {
        'ubigeo': _ubigeoList(_destUbigeo.text.trim()),
        'direccion': _destAddress.text.trim(),
        'codigo_del_domicilio_fiscal': '0000',
      },
      'items': _items.map((it) {
        return {
          'item_id': it['id'],
          'codigo_interno': ApiService.internalCodeOf(it),
          'descripcion': '${it['name'] ?? it['description'] ?? ''}',
          'nombre': '${it['name'] ?? it['description'] ?? ''}',
          'unidad_de_medida': '${it['unit_type_id'] ?? 'NIU'}',
          'cantidad': it['qty'],
        };
      }).toList(),
    };
    if (_mode == '01') {
      payload['transportista'] = {
        'codigo_tipo_documento_identidad': '6',
        'numero_documento': _carrierRuc.text.trim(),
        'apellidos_y_nombres_o_razon_social': _carrierName.text.trim(),
        'numero_mtc': _carrierMtc.text.trim(),
      };
    } else {
      payload['vehiculo'] = {
        'numero_de_placa': _plate.text.trim().toUpperCase(),
        'modelo': _vehModel.text.trim(),
        'marca': _vehBrand.text.trim(),
        'certificado_habilitacion_vehicular': _vehTuc.text.trim(),
      };
      payload['chofer'] = {
        'codigo_tipo_documento_identidad':
            _drvDoc.text.trim().length == 8 ? '1' : '4',
        'numero_documento': _drvDoc.text.trim(),
        'nombres': _drvName.text.trim(),
        'numero_licencia': _drvLicense.text.trim().toUpperCase(),
        'telefono': _drvPhone.text.trim(),
      };
    }
    return payload;
  }

  Future<void> _save() async {
    final error = _validate();
    if (error != null) {
      showSnack(context, error, error: true);
      return;
    }
    setState(() => _saving = true);
    final res = await ApiService.createDispatch(_buildPayload());
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['success'] == true) {
      final data = res['data'] is Map ? res['data'] as Map : {};
      // Se envía a SUNAT enseguida; si falla queda registrada y se reintenta.
      final ext = '${data['external_id'] ?? ''}';
      String extra = '';
      if (ext.isNotEmpty) {
        final sent = await ApiService.sendDispatch(ext);
        extra = sent['success'] == true
            ? ' y enviada a SUNAT'
            : ' (pendiente de envío a SUNAT)';
      }
      if (!mounted) return;
      showSnack(context, 'Guía ${data['number'] ?? ''} emitida$extra');
      Navigator.pop(context, true);
    } else {
      showSnack(context, '${res['message'] ?? 'No se pudo emitir'}', error: true);
    }
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.bold,
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String label, {
    TextInputType? type,
    int? maxLength,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      keyboardType: type,
      maxLength: maxLength,
      decoration: fieldDecoration(label).copyWith(counterText: ''),
    ),
  );

  Widget _picker(
    String label,
    List rows,
    String Function(Map) text,
    void Function(Map) onPick,
  ) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<int>(
        initialValue: null,
        isExpanded: true,
        decoration: fieldDecoration(label),
        items: [
          for (var i = 0; i < rows.length; i++)
            if (rows[i] is Map)
              DropdownMenuItem(
                value: i,
                child: Text(text(rows[i] as Map), overflow: TextOverflow.ellipsis),
              ),
        ],
        onChanged: (i) {
          if (i != null) onPick(rows[i] as Map);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nueva guía de remisión')),
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.local_shipping),
                  label: Text(_saving ? 'Emitiendo...' : 'EMITIR GUÍA'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                _section('Datos generales'),
                DropdownButtonFormField<String>(
                  initialValue: _serie,
                  decoration: fieldDecoration('Serie'),
                  items: _series
                      .whereType<Map>()
                      .map(
                        (s) => DropdownMenuItem(
                          value: '${s['number']}',
                          child: Text('${s['number']}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _serie = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _reason,
                  isExpanded: true,
                  decoration: fieldDecoration('Motivo de traslado'),
                  items: _reasons
                      .whereType<Map>()
                      .map(
                        (r) => DropdownMenuItem(
                          value: '${r['id']}',
                          child: Text(
                            '${r['description']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _reason = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _mode,
                  decoration: fieldDecoration('Modo de transporte'),
                  items: _modes.isEmpty
                      ? const [
                          DropdownMenuItem(
                            value: '01',
                            child: Text('Transporte público'),
                          ),
                          DropdownMenuItem(
                            value: '02',
                            child: Text('Transporte privado'),
                          ),
                        ]
                      : _modes
                            .whereType<Map>()
                            .map(
                              (m) => DropdownMenuItem(
                                value: '${m['id']}',
                                child: Text('${m['description']}'),
                              ),
                            )
                            .toList(),
                  onChanged: (v) => setState(() => _mode = v ?? '02'),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fecha de traslado'),
                  subtitle: Text(_fmt(_shipDate)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _shipDate,
                      firstDate: DateTime.now().subtract(const Duration(days: 7)),
                      lastDate: DateTime.now().add(const Duration(days: 60)),
                    );
                    if (d != null) setState(() => _shipDate = d);
                  },
                ),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _weight,
                        'Peso total (kg)',
                        type: const TextInputType.numberWithOptions(decimal: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(
                        _packages,
                        'N° de bultos',
                        type: TextInputType.number,
                      ),
                    ),
                  ],
                ),
                _section('Destinatario'),
                OutlinedButton.icon(
                  onPressed: _pickCustomer,
                  icon: const Icon(Icons.person_search),
                  label: Text(
                    _customer == null
                        ? 'Elegir cliente'
                        : '${_customer!['number']} - ${_customer!['name']}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    alignment: Alignment.centerLeft,
                  ),
                ),
                _section('Punto de partida'),
                _field(
                  _originUbigeo,
                  'Ubigeo (6 dígitos, ej. 150101)',
                  type: TextInputType.number,
                  maxLength: 6,
                ),
                _field(_originAddress, 'Dirección de partida'),
                _section('Punto de llegada'),
                _field(
                  _destUbigeo,
                  'Ubigeo (6 dígitos)',
                  type: TextInputType.number,
                  maxLength: 6,
                ),
                _field(_destAddress, 'Dirección de llegada'),
                if (_mode == '01') ...[
                  _section('Transportista'),
                  _field(
                    _carrierRuc,
                    'RUC del transportista',
                    type: TextInputType.number,
                    maxLength: 11,
                  ),
                  _field(_carrierName, 'Razón social'),
                  _field(_carrierMtc, 'N° de registro MTC (opcional)'),
                ] else ...[
                  _section('Vehículo'),
                  _picker(
                    'Elegir vehículo registrado',
                    _transports,
                    (v) => '${v['plate_number']} ${v['brand'] ?? ''}',
                    _fillVehicle,
                  ),
                  _field(_plate, 'Placa'),
                  _field(_vehBrand, 'Marca'),
                  _field(_vehModel, 'Modelo'),
                  _field(_vehTuc, 'Certificado de habilitación (opcional)'),
                  _section('Chofer'),
                  _picker(
                    'Elegir chofer registrado',
                    _drivers,
                    (d) => '${d['number']} - ${d['name']}',
                    _fillDriver,
                  ),
                  _field(_drvDoc, 'DNI del chofer', type: TextInputType.number),
                  _field(_drvName, 'Nombres y apellidos'),
                  _field(_drvLicense, 'N° de licencia'),
                  _field(_drvPhone, 'Teléfono (opcional)', type: TextInputType.phone),
                ],
                _section('Productos'),
                for (var i = 0; i < _items.length; i++)
                  Card(
                    child: ListTile(
                      title: Text(
                        '${_items[i]['name'] ?? _items[i]['description']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('${_items[i]['unit_type_id'] ?? ''}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setState(() {
                              final q = (_items[i]['qty'] as double) - 1;
                              if (q <= 0) {
                                _items.removeAt(i);
                              } else {
                                _items[i]['qty'] = q;
                              }
                            }),
                          ),
                          Text(
                            (_items[i]['qty'] as double).toStringAsFixed(
                              (_items[i]['qty'] as double) % 1 == 0 ? 0 : 2,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => setState(
                              () => _items[i]['qty'] =
                                  (_items[i]['qty'] as double) + 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar producto'),
                ),
                _section('Observaciones'),
                _field(_notes, 'Observaciones (opcional)'),
              ],
            ),
    );
  }
}

// ───────────────────────────── Buscadores ─────────────────────────────

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker();

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  List _results = [];
  bool _loading = false;

  Future<void> _search(String q) async {
    if (q.trim().length < 3) return;
    setState(() => _loading = true);
    final res = await ApiService.searchCustomers(q, docType: '03');
    if (!mounted) return;
    setState(() {
      _results = res is List ? res : [];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Destinatario'),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: Column(
          children: [
            SearchField(hint: 'Nombre, DNI o RUC (mín. 3)', onSearch: _search),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                children: [
                  for (final c in _results.whereType<Map>())
                    ListTile(
                      title: Text('${c['name']}'),
                      subtitle: Text('${c['number']}'),
                      onTap: () => Navigator.pop(context, Map.from(c)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCELAR'),
        ),
      ],
    );
  }
}

class _ItemPicker extends StatefulWidget {
  const _ItemPicker();

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  List _results = [];
  bool _loading = false;

  Future<void> _search(String q) async {
    if (q.trim().length < 2) return;
    setState(() => _loading = true);
    final res = await ApiService.searchItems(q);
    if (!mounted) return;
    setState(() {
      _results = res is List ? res : [];
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Producto'),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: Column(
          children: [
            SearchField(hint: 'Nombre o código', onSearch: _search),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                children: [
                  for (final it in _results.whereType<Map>())
                    ListTile(
                      title: Text(
                        '${it['name'] ?? it['description']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('Stock: ${it['stock'] ?? '-'}'),
                      onTap: () => Navigator.pop(context, Map.from(it)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('CANCELAR'),
        ),
      ],
    );
  }
}
