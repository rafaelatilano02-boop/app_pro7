import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/catalog_service.dart';
import '../widgets/common.dart';
import '../widgets/paged_list.dart';

/// Cartera de clientes: buscar, crear (con consulta DNI/RUC) y editar.
/// Con [selectMode] la pantalla devuelve el cliente tocado (para cotizar).
class CustomersScreen extends StatefulWidget {
  final bool selectMode;
  const CustomersScreen({super.key, this.selectMode = false});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _listKey = GlobalKey<PagedListState>();

  Future<void> _openForm([Map? customer]) async {
    final saved = await showFormSheet<bool>(
      context,
      title: customer == null ? 'Nuevo cliente' : 'Editar cliente',
      child: CustomerForm(customer: customer),
    );
    if (saved == true) _listKey.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.selectMode ? 'Elegir cliente' : 'Clientes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Nuevo'),
      ),
      body: PagedList(
        key: _listKey,
        searchHint: 'Buscar por nombre, DNI o RUC...',
        emptyIcon: Icons.people_outline,
        emptyMessage: 'No se encontraron clientes',
        loader: (input, page) =>
            CustomerService.records(input: input, page: page),
        itemBuilder: (ctx, c, reload) {
          final type = CustomerService
                  .identityTypes[c['identity_document_type_id']?.toString()] ??
              (c['identity_document_type_description'] ?? 'Doc').toString();
          final phone = (c['telephone'] ?? '').toString();
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(type == 'RUC' ? Icons.business : Icons.person),
              ),
              title: Text((c['name'] ?? '').toString()),
              subtitle: Text([
                '$type: ${c['number'] ?? ''}',
                if (phone.isNotEmpty) 'Tel: $phone',
              ].join('  ·  ')),
              trailing: widget.selectMode
                  ? IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _openForm(c))
                  : const Icon(Icons.chevron_right),
              onTap: () => widget.selectMode
                  ? Navigator.pop(context, c)
                  : _openForm(c),
            ),
          );
        },
      ),
    );
  }
}

/// Formulario de cliente reutilizable (nuevo o edición).
class CustomerForm extends StatefulWidget {
  final Map? customer;
  const CustomerForm({super.key, this.customer});

  @override
  State<CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<CustomerForm> {
  late String _type = _s('identity_document_type_id', '1');
  late final _number = TextEditingController(text: _s('number'));
  late final _name = TextEditingController(text: _s('name'));
  late final _address = TextEditingController(text: _s('address'));
  late final _email = TextEditingController(text: _s('email'));
  late final _phone = TextEditingController(text: _s('telephone'));
  bool _consulting = false;
  bool _saving = false;

  String _s(String key, [String fallback = '']) {
    final v = widget.customer?[key];
    return (v == null || v.toString() == 'null') ? fallback : v.toString();
  }

  Future<void> _consult() async {
    final doc = _number.text.trim();
    if (doc.length != 8 && doc.length != 11) {
      showSnack(context, 'Ingresa 8 dígitos (DNI) o 11 (RUC)', error: true);
      return;
    }
    setState(() => _consulting = true);
    final res = await ApiService.consultDocument(doc);
    if (!mounted) return;
    setState(() => _consulting = false);
    if (res is Map && res['success'] == true && res['data'] is Map) {
      final d = res['data'];
      setState(() {
        _type = doc.length == 11 ? '6' : '1';
        _name.text =
            (d['name'] ?? d['nombre_completo'] ?? d['razon_social'] ?? '')
                .toString();
        final addr = (d['address'] ?? d['direccion'] ?? '').toString();
        if (addr.isNotEmpty) _address.text = addr;
      });
    } else {
      showSnack(
          context,
          (res is Map ? res['message'] : null)?.toString() ??
              'No se encontraron datos en SUNAT/RENIEC',
          error: true);
    }
  }

  Future<void> _save() async {
    if (_number.text.trim().isEmpty || _name.text.trim().isEmpty) {
      showSnack(context, 'Ingresa el número y el nombre', error: true);
      return;
    }
    setState(() => _saving = true);
    final res = await CustomerService.save(
      id: widget.customer?['id'],
      identityTypeId: _type,
      number: _number.text,
      name: _name.text,
      address: _address.text,
      email: _email.text,
      telephone: _phone.text,
      addresses: widget.customer?['addresses'] is List
          ? widget.customer!['addresses']
          : const [],
      locationId: widget.customer?['location_id'] is List
          ? widget.customer!['location_id']
          : const [],
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['duplicate'] == true) {
      showSnack(context, 'Cliente ya ha sido registrado', error: true);
      Navigator.pop(context);
      return;
    }
    if (res['success'] == true) {
      showSnack(context, '${res['message'] ?? 'Cliente guardado'}');
      Navigator.pop(context, true);
    } else {
      showSnack(context, '${res['message'] ?? 'No se pudo guardar'}',
          error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
        initialValue:
            CustomerService.identityTypes.containsKey(_type) ? _type : '0',
        key: ValueKey(_type),
        decoration: fieldDecoration('Tipo de documento'),
        items: CustomerService.identityTypes.entries
            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
            .toList(),
        onChanged: (v) => setState(() => _type = v ?? '1'),
      ),
      gap,
      Row(children: [
        Expanded(
          child: TextField(
            controller: _number,
            keyboardType: TextInputType.number,
            decoration: fieldDecoration('Número *', icon: Icons.badge),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          onPressed: _consulting ? null : _consult,
          child: _consulting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Consultar'),
        ),
      ]),
      gap,
      TextField(
          controller: _name,
          textCapitalization: TextCapitalization.characters,
          decoration: fieldDecoration('Nombre o razón social *',
              icon: Icons.person)),
      gap,
      TextField(
          controller: _address,
          decoration: fieldDecoration('Dirección', icon: Icons.place)),
      gap,
      Row(children: [
        Expanded(
            child: TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: fieldDecoration('Teléfono', icon: Icons.phone))),
        const SizedBox(width: 8),
        Expanded(
            child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: fieldDecoration('Correo', icon: Icons.email))),
      ]),
      const SizedBox(height: 20),
      FilledButton.icon(
        onPressed: _saving ? null : _save,
        icon: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.save),
        label: const Text('Guardar'),
      ),
    ]);
  }
}
