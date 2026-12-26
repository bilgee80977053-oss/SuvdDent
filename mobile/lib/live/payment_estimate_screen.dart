import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';
import '../app/clinical_widgets.dart';
import 'clinical_service_details.dart';
import 'dental_api.dart';
import 'live_flow_controller.dart';
import 'models.dart';

/// The screen never charges a card, fabricates a QR or issues a paid receipt.
/// All monetary service prices come from the authenticated server estimate.
class PaymentEstimateScreen extends StatefulWidget {
  const PaymentEstimateScreen({
    super.key,
    required this.api,
    required this.appointment,
    this.allowEstimateEmail = true,
    this.sessionFlow,
  });

  final DentalApi api;
  final Appointment appointment;
  final bool allowEstimateEmail;
  final LiveFlowController? sessionFlow;

  @override
  State<PaymentEstimateScreen> createState() => _PaymentEstimateScreenState();
}

class _PaymentEstimateScreenState extends State<PaymentEstimateScreen> {
  Future<PaymentEstimate?>? _estimate;
  AuthSession? _session;
  bool get _validSession =>
      widget.api.authenticated &&
      (widget.sessionFlow == null ||
          (_session != null &&
              identical(widget.sessionFlow!.session, _session) &&
              identical(widget.sessionFlow!.api, widget.api)));
  String _method = 'qpay';
  String _delivery = 'email';
  bool _sendingEmail = false;
  String? _emailResult;
  int _selectionVersion = 0;

  static const _methods = <(String, String, IconData, String)>[
    (
      'qpay',
      'QPay / QR',
      Icons.qr_code_2_rounded,
      'Баталгаатай нэхэмжлэх, QR болон төлбөр шалгах серверийн холболт шаардлагатай.',
    ),
    (
      'card',
      'Банкны карт / POS',
      Icons.credit_card_rounded,
      'Эмнэлгийн төлбөрийн терминал эсвэл баталгаажсан картын gateway шаардлагатай.',
    ),
    (
      'transfer',
      'Дансны шилжүүлэг',
      Icons.account_balance_outlined,
      'Эмнэлгийн албан ёсны данс болон гүйлгээ тулгалтын баталгаажуулалт шаардлагатай.',
    ),
    (
      'bankapp',
      'Банкны апп',
      Icons.phone_android_rounded,
      'Мерчантын deeplink/QR нэхэмжлэхийг баталгаатай төлбөрийн үйлчилгээ үүсгэнэ.',
    ),
    (
      'cash',
      'Бэлэн мөнгө',
      Icons.payments_outlined,
      'Зөвхөн эмнэлгийн касс төлбөр хүлээн авч баталгаажуулсны дараа баримт гарна.',
    ),
    (
      'corporate',
      'Байгууллагын нэхэмжлэх',
      Icons.business_outlined,
      'Эмнэлгийн гэрээ, нэхэмжлэл ба баталгаажуулалтын тусдаа үйл явц шаардлагатай.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _session = widget.sessionFlow?.session;
    widget.sessionFlow?.addListener(_sessionChanged);
    _load();
  }

  @override
  void didUpdateWidget(covariant PaymentEstimateScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionFlow != widget.sessionFlow) {
      oldWidget.sessionFlow?.removeListener(_sessionChanged);
      widget.sessionFlow?.addListener(_sessionChanged);
    }
    if (oldWidget.sessionFlow == widget.sessionFlow &&
        oldWidget.api == widget.api &&
        oldWidget.appointment.id == widget.appointment.id &&
        oldWidget.appointment.serviceId == widget.appointment.serviceId) {
      return;
    }
    _session = widget.sessionFlow?.session;
    _selectionVersion++;
    _method = 'qpay';
    _delivery = 'email';
    _sendingEmail = false;
    _emailResult = null;
    _load();
  }

  void _sessionChanged() {
    if (!mounted || _validSession) return;
    setState(() {
      _selectionVersion++;
      _estimate = null;
      _emailResult = null;
      _sendingEmail = false;
    });
  }

  @override
  void dispose() {
    widget.sessionFlow?.removeListener(_sessionChanged);
    super.dispose();
  }

  void _showInformation(String title, String text, IconData icon) {
    if (!_validSession) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: ClinicalHeader(onBack: () => Navigator.maybePop(context)),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    ClinicalPageIntro(
                      eyebrow: 'ЗӨВХӨН МЭДЭЭЛЭЛ',
                      title: title,
                      description: text,
                    ),
                    const SizedBox(height: 16),
                    ClinicalInfoPanel(
                      title: 'Баталгаажуулалт',
                      children: [
                        Icon(icon, color: MidnightColors.accentOf(context)),
                        const Text(
                          'Эндээс төлбөр хийхгүй, төлсөн баримт олгохгүй.',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _load() {
    if (!_validSession) {
      _estimate = null;
      return;
    }
    _estimate = _readEstimate();
  }

  // Catch while the request is in flight, not only after the next frame
  // installs FutureBuilder's listener. An immediate failed refresh is an
  // unavailable estimate, never an uncaught asynchronous error.
  Future<PaymentEstimate?> _readEstimate() async {
    try {
      return await widget.api.paymentEstimate(
        widget.appointment.id,
        expectedServiceId: widget.appointment.serviceId,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendEstimateEmail() async {
    if (!_validSession ||
        _sendingEmail ||
        !widget.allowEstimateEmail ||
        widget.api.settings.isSandboxCatalog) {
      return;
    }
    final selection = _selectionVersion;
    setState(() {
      _sendingEmail = true;
      _emailResult = null;
    });
    try {
      final result = await widget.api.emailPaymentEstimate(
        widget.appointment.id,
      );
      if (!mounted || selection != _selectionVersion) return;
      setState(() => _emailResult = result);
    } on ApiFailure catch (e) {
      if (!mounted || selection != _selectionVersion) return;
      setState(() => _emailResult = e.message);
    } catch (_) {
      if (!mounted || selection != _selectionVersion) return;
      setState(
        () => _emailResult = 'Имэйл илгээлтийг баталгаажуулж чадсангүй.',
      );
    } finally {
      if (mounted && selection == _selectionVersion) {
        setState(() => _sendingEmail = false);
      }
    }
  }

  String _estimateText(PaymentEstimate quote) {
    final low = quote.minPriceMnt;
    final high = quote.maxPriceMnt;
    if (low == null) return 'Тариф баталгаажаагүй';
    if (high == null || low == high) return mnt(low);
    return '${mnt(low)} – ${mnt(high)}';
  }

  String _preview(PaymentEstimate quote) => [
    'Suvd Dent',
    'Дархан-Уул • Suvd Dent',
    if (!widget.api.settings.isSandboxCatalog)
      'Сонгосон төлбөрийн арга: ${_methods.firstWhere((m) => m.$1 == _method).$2}',
    'ҮНИЙН МЭДЭЭЛЛИЙН ТӨСӨЛ (ТӨЛБӨРИЙН БАРИМТ БИШ)',
    'Захиалгын дугаар: ${quote.appointmentId}',
    'Үйлчилгээ: ${quote.serviceName}',
    'Эмнэлгийн бүртгэл дэх үнэ: ${_estimateText(quote)}',
    'Нэмэлт ажилбар: үзлэгийн дараа тогтооно',
    'Хөнгөлөлт: баталгаажаагүй',
    'Татвар/НӨАТ: эмнэлгийн тооцоогоор баталгаажна',
    'Эцсийн төлөх дүн: баталгаажаагүй',
    'Төлбөрийн гүйлгээ: энэ аппд баталгаажаагүй',
    'Энэ баримт нь төлбөр төлснийг нотлохгүй.',
  ].join('\n');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: ClinicalHeader(onBack: () => Navigator.maybePop(context)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: FutureBuilder<PaymentEstimate?>(
            future: _estimate,
            builder: (context, snapshot) {
              if (!_validSession) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Үнийн мэдээлэл харах боломжгүй. Дахин нэвтэрнэ үү.',
                    ),
                  ),
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError || snapshot.data == null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: MidnightColors.accentOf(context),
                          size: 42,
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Үнийн мэдээллийг авах боломжгүй байна. '
                          'Серверийн холболтыг шалгана уу.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton(
                          onPressed: () => setState(_load),
                          child: const Text('Дахин оролдох'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final q = snapshot.data!;
              return ListView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 38),
                children: [
                  const ClinicalPageIntro(
                    eyebrow: 'СУВД ДЕНТ  •  ҮНИЙН МЭДЭЭЛЭЛ',
                    title: 'Төлбөрийн дэлгэрэнгүй',
                    description:
                        'Үйлчилгээний урьдчилсан үнэ өөрчлөгдөж болно. '
                        'Энэ нь төлбөр төлөх нэхэмжлэх биш.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _sendingEmail
                        ? null
                        : () {
                            if (!_validSession || _sendingEmail) return;
                            setState(() {
                              _emailResult = null;
                              _load();
                            });
                          },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Урьдчилсан үнийг дахин шалгах'),
                  ),
                  const SizedBox(height: 23),
                  ClinicalInfoPanel(
                    title: 'Үнийн задаргаа',
                    children: [
                      ClinicalDetail('Захиалга', '#${q.appointmentId}'),
                      const Divider(),
                      ClinicalDetail('Үйлчилгээ', q.serviceName),
                      const Divider(),
                      ClinicalDetail('Үндсэн тариф', _estimateText(q)),
                      const Divider(),
                      const ClinicalDetail(
                        'Нэмэлт ажилбар',
                        'Оношилгоо, эмчилгээний явцад тодорхойлно',
                      ),
                      const Divider(),
                      const ClinicalDetail(
                        'Хөнгөлөлт',
                        'Баталгаажсан хөнгөлөлт одоогоор алга',
                      ),
                      const Divider(),
                      const ClinicalDetail(
                        'Татвар, бусад зардал',
                        'Эмнэлгийн эцсийн тооцоогоор баталгаажна',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: MidnightColors.selectedOf(context),
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ЭЦСИЙН ТӨЛӨХ ДҮН',
                          style: TextStyle(
                            color: MidnightColors.accentOf(context),
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          q.isFinalAmount && q.totalDueMnt != null
                              ? mnt(q.totalDueMnt!)
                              : 'Одоогоор баталгаажаагүй',
                          style: TextStyle(
                            color: MidnightColors.textOf(context),
                            fontWeight: FontWeight.w800,
                            fontSize: 22,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          q.priceExplanation,
                          style: TextStyle(
                            color: MidnightColors.mutedOf(context),
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!widget.api.settings.isSandboxCatalog) ...[
                    const SizedBox(height: 26),
                    Text(
                      'Төлбөрийн хэрэгсэл',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Арга сонгоход тухайн төлбөрийн шаардлага гарна. '
                      'Серверээр баталгаажаагүй гүйлгээг эндээс хийхгүй.',
                      style: TextStyle(
                        fontSize: 12,
                        color: MidnightColors.mutedOf(context),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ..._methods.map((method) => _methodCard(method)),
                    const SizedBox(height: 13),
                    AnimatedSwitcher(
                      duration: clinicalMotion(context, 200),
                      child: Container(
                        key: ValueKey(_method),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: MidnightColors.selectedOf(context),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          _methods.firstWhere((m) => m.$1 == _method).$4,
                          style: TextStyle(
                            color: MidnightColors.textOf(context),
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        final method = _methods.firstWhere(
                          (m) => m.$1 == _method,
                        );
                        _showInformation(method.$2, method.$4, method.$3);
                      },
                      icon: const Icon(Icons.info_outline_rounded),
                      label: const Text('Сонгосон аргын мэдээлэл'),
                    ),
                    const SizedBox(height: 19),
                    AnimatedSwitcher(
                      duration: clinicalMotion(context, 190),
                      child: Card(
                        key: ValueKey('preview-$_method'),
                        child: Padding(
                          padding: const EdgeInsets.all(17),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'ҮНИЙН МЭДЭЭЛЛИЙН ТӨСӨЛ',
                                style: TextStyle(
                                  color: MidnightColors.textOf(context),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Арга: ${_methods.firstWhere((m) => m.$1 == _method).$2}',
                                style: TextStyle(
                                  color: MidnightColors.accentOf(context),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 9),
                              ClinicalDetail('Захиалга', '#${q.appointmentId}'),
                              ClinicalDetail('Үйлчилгээ', q.serviceName),
                              ClinicalDetail('Үнийн хүрээ', _estimateText(q)),
                              const Divider(),
                              Text(
                                'Гүйлгээний баримт биш • Эцсийн дүн баталгаажаагүй',
                                style: TextStyle(
                                  color: MidnightColors.mutedOf(context),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (widget.allowEstimateEmail &&
                      !widget.api.settings.isSandboxCatalog) ...[
                    const SizedBox(height: 28),
                    Text(
                      'Баримт авах сонголт',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'email',
                          label: Text('Имэйл'),
                          icon: Icon(Icons.mail_outline),
                        ),
                        ButtonSegment(
                          value: 'paper',
                          label: Text('Хэвлэмэл'),
                          icon: Icon(Icons.print_outlined),
                        ),
                      ],
                      selected: {_delivery},
                      onSelectionChanged: (values) {
                        setState(() => _delivery = values.first);
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _delivery == 'email'
                          ? 'Төлбөрийг эмнэлэг баталгаажуулсны дараа '
                                'баримтыг бүртгэлтэй имэйл хаягаар илгээх боломжтой болно.'
                          : 'Төлбөр баталгаажсаны дараа эмнэлгийн кассаас '
                                'хэвлэмэл баримт авах боломжтой.',
                      style: TextStyle(
                        color: MidnightColors.mutedOf(context),
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    if (_delivery == 'email') ...[
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _sendingEmail ? null : _sendEstimateEmail,
                        icon: _sendingEmail
                            ? SizedBox(
                                width: 19,
                                height: 19,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimary,
                                ),
                              )
                            : const Icon(Icons.send_outlined),
                        label: const Text('Үнийн мэдээллийг имэйлээр авах'),
                      ),
                      if (_emailResult != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            _emailResult!,
                            style: TextStyle(
                              color: MidnightColors.accentOf(context),
                              fontSize: 13,
                            ),
                          ),
                        ),
                    ],
                  ],
                  const SizedBox(height: 18),
                  if (!widget.api.settings.isSandboxCatalog)
                    OutlinedButton.icon(
                      onPressed: () => _showInformation(
                        'Баримтын мэдээлэл',
                        'Энэ нь үнийн мэдээллийн төсөл. Баталгаатай төлбөрийн '
                            'бүртгэл болон баримтыг эмнэлгээс лавлана уу.',
                        Icons.receipt_long_outlined,
                      ),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('Баримтын мэдээлэл'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _preview(q)));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Үнийн мэдээллийн төсөл хууллаа. '
                            'Энэ нь төлсөн баримт биш.',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Үнийн мэдээллийн төслийг хуулах'),
                  ),
                  const SizedBox(height: 16),
                  if (widget.api.settings.isSandboxCatalog)
                    const Text(
                      'Сургалтын хувилбар. Төлбөр, баримт болон имэйл илгээхгүй.',
                    )
                  else
                    Text(
                      'Энд төлбөр хүлээн авахгүй, э-баримт гаргахгүй. '
                      'Үнийн мэдээллийн төслийг төлбөрийн баталгаа гэж '
                      'үзэхгүй.',
                      style: TextStyle(
                        color: MidnightColors.mutedOf(context),
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _methodCard((String, String, IconData, String) method) {
    final selected = _method == method.$1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: AnimatedContainer(
        duration: clinicalMotion(context, 180),
        curve: Curves.easeInOutCubic,
        decoration: BoxDecoration(
          color: selected
              ? MidnightColors.selectedOf(context)
              : MidnightColors.surfaceOf(context),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: selected
                ? MidnightColors.accentOf(context)
                : MidnightColors.lineOf(context),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: () => setState(() => _method = method.$1),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Icon(method.$3, color: MidnightColors.accentOf(context)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    method.$2,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: MidnightColors.textOf(context),
                    ),
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected
                      ? MidnightColors.accentOf(context)
                      : MidnightColors.mutedOf(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
