import 'package:flutter/material.dart';
import '../repositories/platform_repository.dart';
import 'about_comunhao.dart';

class ComunhaoSupportPage extends StatefulWidget {
  const ComunhaoSupportPage({required this.appCode, super.key});
  final String appCode;
  @override
  State<ComunhaoSupportPage> createState() => _ComunhaoSupportPageState();
}

class _ComunhaoSupportPageState extends State<ComunhaoSupportPage> {
  final _message = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_message.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escreve a mensagem para a Central.')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await PlatformRepository().sendSupportMessage(
        message: _message.text,
        appCode: widget.appCode,
      );
      if (!mounted) return;
      _message.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mensagem enviada para a Central.')),
      );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nao foi possivel enviar agora. Tenta novamente.'),
          ),
        );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Suporte Comunhao')),
    body: LayoutBuilder(
      builder: (context, constraints) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: EdgeInsets.all(constraints.maxWidth < 520 ? 16 : 24),
            children: [
        const ListTile(
          leading: Icon(Icons.support_agent_outlined),
          title: Text('Fala com a Central'),
          subtitle: Text(
            'A tua mensagem sera recebida pela equipa de suporte.',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _message,
          minLines: 6,
          maxLines: 12,
          decoration: const InputDecoration(
            labelText: 'Mensagem',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _sending ? null : _send,
          icon: const Icon(Icons.send_outlined),
          label: Text(_sending ? 'A enviar...' : 'Enviar para a Central'),
        ),
        const SizedBox(height: 24),
        const ComunhaoFooter(compact: false),
            ],
          ),
        ),
      ),
    ),
  );
}
