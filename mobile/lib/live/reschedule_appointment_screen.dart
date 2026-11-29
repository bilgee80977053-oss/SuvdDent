import 'package:flutter/material.dart';

import '../app/clinical_widgets.dart';

import 'appointment_success_actions.dart';
import 'live_flow_controller.dart';
import 'live_presentation.dart';

class RescheduleAppointmentScreen extends StatelessWidget {
  final LiveFlowController flow;
  final RescheduleDraft draft;
  final VoidCallback? onSuccessHome, onSuccessAppointments;

  const RescheduleAppointmentScreen({
    super.key,
    required this.flow,
    required this.draft,
    this.onSuccessHome,
    this.onSuccessAppointments,
  });

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: flow,
    builder: (context, _) {
      final active = flow.session != null && identical(flow.reschedule, draft);
      final canChoose = !flow.busy && !draft.uncertain;
      final availability = draft.availability;
      final selection = draft.selection;
      final replacement = draft.replacement;
      return PopScope(
        canPop: !active || !flow.busy,
        child: Scaffold(
          appBar: AppBar(title: const Text('Захиалгын цаг шилжүүлэх')),
          bottomNavigationBar: active && replacement == null
              ? SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: SizedBox(
                        width: double.infinity,
                        child: MidnightPress(
                          enabled: !flow.busy && selection != null,
                          child: FilledButton(
                            onPressed: flow.busy || selection == null
                                ? null
                                : flow.submitReschedule,
                            child: Text(
                              draft.uncertain
                                  ? 'Ижил хүсэлтээр дахин шалгах'
                                  : 'Шинэ цаг баталгаажуулах',
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          body: !active
              ? const Center(child: Text('Дахин нэвтэрнэ үү.'))
              : SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          if (flow.busy)
                            const LinearProgressIndicator(
                              semanticsLabel: 'Ачаалж байна',
                            ),
                          if (flow.error != null)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                flow.error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          if (replacement != null) ...[
                            if (replacement.status == 'Confirmed' &&
                                onSuccessHome != null &&
                                onSuccessAppointments != null)
                              AppointmentSuccessActions(
                                onHome: flow.busy ? null : onSuccessHome,
                                onAppointments: flow.busy
                                    ? null
                                    : onSuccessAppointments,
                              )
                            else
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  replacement.status == 'Confirmed'
                                      ? 'Шинэ цаг баталгаажлаа.'
                                      : 'Цаг шилжсэн боловч тухайн шинэ захиалга одоо идэвхгүй байна.',
                                ),
                              ),
                            AppointmentDetailsCard(
                              appointment: replacement,
                              doctorName:
                                  replacement.doctorProfileId ==
                                      draft.source.doctorProfileId
                                  ? draft.source.doctorName
                                  : null,
                              serviceName:
                                  replacement.serviceId ==
                                      draft.source.serviceId
                                  ? draft.source.serviceName
                                  : null,
                            ),
                          ] else ...[
                            const PatientPageHeading(
                              icon: Icons.edit_calendar_outlined,
                              title: 'Анхны захиалгын мэдээлэл',
                              description: 'Одоогийн цаг болон боломжит шинэ цагийг шалгана уу.',
                            ),
                            const SizedBox(height: 12),
                            AppointmentDetailsCard(appointment: draft.source),
                            const SizedBox(height: 12),
                            if (draft.uncertain)
                              const Text(
                                'Өмнөх хүсэлтийн үр дүн тодорхойгүй. Ижил хүсэлтээр шалгахаас өмнө шинэ цаг бүү сонгоорой.',
                              )
                            else ...[
                              const Text(
                                'Шинэ цаг батлагдсаны дараа л хуучин цаг чөлөөлөгдөнө. Эмч болон үйлчилгээ өөрчлөгдөхгүй.',
                              ),
                              const SizedBox(height: 8),
                              Text(LiveLabels.date(draft.date)),
                              OutlinedButton(
                                onPressed: canChoose
                                    ? () async {
                                        final date =
                                            await showMongolianDatePicker(
                                              context,
                                              draft.date,
                                              timeZoneId:
                                                  draft.source.clinicTimeZoneId,
                                            );
                                        if (context.mounted &&
                                            date != null &&
                                            identical(flow.reschedule, draft)) {
                                          await flow.loadRescheduleSlots(
                                            onDate: calendarDate(date),
                                          );
                                        }
                                      }
                                    : null,
                                child: const Text('Өөр огноо сонгох'),
                              ),
                              OutlinedButton(
                                onPressed: canChoose
                                    ? () => flow.loadRescheduleSlots()
                                    : null,
                                child: const Text('Боломжит цагийг шинэчлэх'),
                              ),
                            ],
                            if (availability != null) ...[
                              Text(LiveLabels.zone(availability.timeZoneId)),
                              const SizedBox(height: 8),
                              if (availability.slots.isEmpty)
                                const Text('Энэ өдөр боломжит цаг алга.'),
                              if (!draft.uncertain)
                                LiveSlotChoices(
                                  page: availability,
                                  selected: selection,
                                  enabled: canChoose,
                                  onSelected: flow.selectRescheduleSlot,
                                ),
                              if (selection != null)
                                BookingTimeSummary(
                                  slot: selection,
                                  date: availability.date,
                                  timeZoneId: availability.timeZoneId,
                                ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
