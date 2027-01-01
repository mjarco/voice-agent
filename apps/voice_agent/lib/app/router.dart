import 'package:go_router/go_router.dart';
import 'package:voice_agent/features/money/presentation/money_row.dart';
import 'package:voice_agent/features/money/presentation/money_screen.dart';
import 'package:voice_agent/features/money/presentation/movement_screen.dart';
import 'package:voice_agent/app/app_shell_scaffold.dart';
import 'package:flutter/widgets.dart';
import 'package:voice_agent/features/files/presentation/file_screens.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_screen.dart';
import 'package:voice_agent/features/chat/presentation/conversations_screen.dart';
import 'package:voice_agent/features/chat/presentation/thread_screen.dart';
import 'package:voice_agent/features/matters/presentation/matter_detail_screen.dart';
import 'package:voice_agent/features/matters/presentation/matter_form_screen.dart';
import 'package:voice_agent/features/matters/presentation/matters_screen.dart';
import 'package:voice_agent/features/pins/presentation/pin_detail_screen.dart';
import 'package:voice_agent/features/pins/presentation/pin_form_screen.dart';
import 'package:voice_agent/features/pins/presentation/pins_screen.dart';
import 'package:voice_agent/features/places/presentation/places_screen.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:voice_agent/features/files/presentation/owner_files_section.dart';
import 'package:voice_agent/features/routines/presentation/routine_detail_screen.dart';
import 'package:voice_agent/features/routines/presentation/routine_form_screen.dart';
import 'package:voice_agent/features/routines/presentation/routines_section.dart';
import 'package:voice_agent/features/history/history_screen.dart';
import 'package:voice_agent/features/history/transcript_detail_screen.dart';
import 'package:voice_agent/features/recording/presentation/recording_screen.dart';
import 'package:voice_agent/features/debug/notifications_debug_screen.dart';
import 'package:voice_agent/features/diet/presentation/diet_day_screen.dart';
import 'package:voice_agent/features/diet/presentation/meal_action_card.dart';
import 'package:voice_agent/features/diet/presentation/menu_screen.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:voice_agent/features/diet/presentation/own_meals_screen.dart';
import 'package:voice_agent/features/diet/presentation/recipe_screen.dart';
import 'package:voice_agent/features/diet/presentation/target_screen.dart';
import 'package:voice_agent/features/recording/presentation/conversation_field.dart';
import 'package:voice_agent/features/today/presentation/day_story_view.dart';
import 'package:voice_agent/features/today/presentation/today_screen.dart';
import 'package:voice_agent/features/location_log/presentation/location_log_screen.dart';
import 'package:voice_agent/features/settings/advanced_settings_screen.dart';
import 'package:voice_agent/features/settings/settings_screen.dart';
import 'package:voice_agent/features/shopping/presentation/shopping_screen.dart';
import 'package:voice_agent/features/triage/presentation/reminder_tap_screen.dart';

GoRouter createRouter({String initialLocation = '/today'}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return AppShellScaffold(navigationShell: navigationShell);
      },
      branches: [
        // Branch 0: Dziś, the start screen (V1 of the redesign, workspace
        // discussion 2026-11-va-meals-dashboard, 06): the day as
        // personal-agent tells it, with the conversation field.
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/today',
              builder: (context, state) =>
                  TodayScreen(
                    field: const ConversationField(),
                    money: const MoneyRow(),
                    openFile: (context, ref, path) =>
                        openTreePath(context, ref, path, isDir: false),
                  ),
            ),
          ],
        ),
        // Branch 1: Agenda, with every routine to manage in a folded section
        // at its end (ADR-ARCH-012); a routine's pages stay in this branch.
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/agenda',
              builder: (context, state) =>
                  const AgendaScreen(footer: RoutinesSection()),
              routes: [
                GoRoute(
                  path: 'routines/new',
                  builder: (context, state) => const RoutineFormScreen(),
                ),
                GoRoute(
                  path: 'routines/:id',
                  builder: (context, state) {
                    final id = state.pathParameters['id']!;
                    return _commitment(id);
                  },
                  routes: [
                    GoRoute(
                      path: 'edit',
                      builder: (context, state) => RoutineFormScreen(
                        editId: state.pathParameters['id']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        // Branch 2: Sprawy (Matters) (ADR-CORE-118 of personal-agent), in the place
        // Routines had until ADR-ARCH-012.
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/matters',
              builder: (context, state) => const MattersScreen(),
              routes: [
                GoRoute(
                  path: 'new',
                  builder: (context, state) => const MatterFormScreen(),
                ),
                GoRoute(
                  path: ':id',
                  builder: (context, state) => _matter(state.pathParameters['id']!),
                ),
              ],
            ),
          ],
        ),
        // Branch 3: Zakupy
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/shopping',
              // `?store=diy,garden`: a tap on an arrival alert, already
              // checked by arrivalRoute (ADR-NOTIF-003).
              builder: (context, state) => ShoppingScreen(
                tap: state.extra,
                placeTypes: [
                  for (final t
                      in (state.uri.queryParameters['store'] ?? '').split(','))
                    if (t.isNotEmpty) t,
                ],
              ),
            ),
          ],
        ),
        // Branch 4: Rozmowy (Chat)
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/chat',
              builder: (_, _) => const ConversationsScreen(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (_, state) {
                    final id = state.pathParameters['id']!;
                    return ThreadScreen(
                      conversationId: id,
                      actionCard: (a) => MealActionCard(action: a),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    // Record — outside the shell since V1 of the redesign: the mic lives in
    // the conversation field; this screen is the diagnostics of the voice
    // session (segments, speech settings) and the phone's transcript history,
    // reached from Settings.
    GoRoute(
      path: '/record',
      builder: (context, state) => const RecordingScreen(),
      routes: [
        GoRoute(
          path: 'history',
          builder: (context, state) => const HistoryScreen(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (context, state) {
                final id = state.pathParameters['id']!;
                return TranscriptDetailScreen(transcriptId: id);
              },
            ),
          ],
        ),
      ],
    ),
    // Opened over Dziś from its blocks, outside the shell like
    // /conversation/:id, so Back returns to Dziś: a task and a matter.
    GoRoute(
      path: '/routine/:id',
      builder: (context, state) =>
          _commitment(state.pathParameters['id']!),
      routes: [
        // The form opens over the task, outside the shell like it: a push
        // of the Agenda's own form from here left an empty Agenda.
        GoRoute(
          path: 'edit',
          builder: (context, state) =>
              RoutineFormScreen(editId: state.pathParameters['id']!),
        ),
      ],
    ),
    // A timed reminder's tap: a triage's talk or the agenda (A2 of the triage).
    GoRoute(
      path: '/reminder/:routineId',
      builder: (context, state) =>
          ReminderTapScreen(routineId: state.pathParameters['routineId']!),
    ),
    GoRoute(
      path: '/matter/:id',
      builder: (context, state) => _matter(state.pathParameters['id']!),
    ),
    // The diet (05 of the discussion): no tab of its own; reached from Dziś,
    // the top bar and, later, the widget.
    GoRoute(
      path: '/diet',
      builder: (context, state) => DietDayScreen(
        day: state.uri.queryParameters['day'],
        // ADR-NET-009: the meal a reply logged, with Popraw and Cofnij.
        field: ConversationField(diet: true, actionCard: (a) => MealActionCard(action: a)),
      ),
      routes: [
        GoRoute(path: 'menu', builder: (context, state) => const MenuScreen()),
        GoRoute(
          path: 'own-meals',
          builder: (context, state) => const OwnMealsScreen(),
          routes: [
            // One recipe; `extra`: the row it was opened from, shown at once.
            GoRoute(
              path: ':id',
              builder: (context, state) => RecipeScreen(
                id: state.pathParameters['id']!,
                initial: state.extra is DietOwnMeal ? state.extra! as DietOwnMeal : null,
              ),
            ),
          ],
        ),
        GoRoute(path: 'target', builder: (context, state) => const TargetScreen()),
      ],
    ),
    // The ledger's questions and a movement typed by hand; reached from Dziś.
    GoRoute(
      path: '/money',
      builder: (context, state) => const MoneyScreen(),
      routes: [
        GoRoute(
          path: 'new',
          builder: (context, state) => const MovementScreen(),
        ),
        GoRoute(
          path: ':id',
          builder: (context, state) =>
              // An id that is no number finds no movement.
              MovementScreen(id: int.tryParse(state.pathParameters['id']!) ?? 0),
        ),
      ],
    ),
    // Places — top-level like Pins, reached from the Shopping and Record app
    // bars; a place is named standing there, so it is rare, and not a tab.
    GoRoute(path: '/places', builder: (context, state) => const PlacesScreen()),
    // The routines' old addresses lead to the Agenda, where they live since
    // ADR-ARCH-012.
    GoRoute(
      path: '/routines',
      // A parent's redirect runs for its children too; only the list itself
      // goes to the Agenda.
      redirect: (context, state) =>
          state.uri.path == '/routines' ? '/agenda' : null,
      routes: [
        GoRoute(
          path: ':id',
          redirect: (context, state) => state.uri.path.endsWith('/edit')
              ? null
              : '/agenda/routines/${state.pathParameters['id']}',
          routes: [
            GoRoute(
              path: 'edit',
              redirect: (context, state) =>
                  '/agenda/routines/${state.pathParameters['id']}/edit',
            ),
          ],
        ),
      ],
    ),
    // Pins — top-level (full-screen, outside shell) so the saved-references
    // screen is reachable from anywhere: the Record landing screen's app bar
    // and the Chat app bar both push '/pins' (P045 + quick-access).
    GoRoute(
      path: '/pins',
      builder: (context, state) => const PinsScreen(),
      routes: [
        GoRoute(
          path: 'new',
          builder: (context, state) =>
              PinFormScreen(initialText: state.extra as String?),
        ),
        GoRoute(
          path: ':id',
          builder: (context, state) =>
              PinDetailScreen(recordId: state.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'edit',
              // The form edits the pin it is given; without one, the pin's
              // screen is the place to start from.
              redirect: (context, state) => state.extra is PinDetail
                  ? null
                  : '/pins/${state.pathParameters['id']}',
              builder: (context, state) =>
                  PinFormScreen(pin: state.extra! as PinDetail),
            ),
          ],
        ),
      ],
    ),
    // Conversation thread — top-level (outside shell), so a specific thread
    // can be opened from anywhere (e.g. a pin's "open source conversation").
    // The in-shell `/chat/:id` cannot be pushed from outside the shell: pushing
    // it builds the shell at the chat branch's *default* location (the
    // conversations list), dropping the `:id`. This standalone route renders
    // the same full-screen ThreadScreen with a back button to the caller.
    GoRoute(
      path: '/conversation/:id',
      builder: (_, state) {
        final q = state.uri.queryParameters;
        final id = state.pathParameters['id']!;
        return ThreadScreen(
          conversationId: id,
          subject: q['matter'] != null
              ? UtteranceSubject.matter(q['matter']!)
              : q['subject'] == 'diet'
                  ? UtteranceSubject.diet
                  : UtteranceSubject.day,
          actionCard: (a) => MealActionCard(action: a),
          // Typed in the conversation field: the thread sends it.
          initialText: state.extra is String ? state.extra! as String : null,
        );
      },
    ),
    // A day's story (ADR-NET-010), from Dziś's title or its evening block.
    GoRoute(
      path: '/day/:date',
      builder: (_, state) => DayStoryScreen(day: state.pathParameters['date']!),
    ),
    // Settings — outside shell (full-screen, no bottom nav)
    GoRoute(
      path: '/settings',
      builder: (context, state) => const SettingsScreen(),
      routes: [
        GoRoute(
          path: 'advanced',
          builder: (context, state) => const AdvancedSettingsScreen(),
        ),
        GoRoute(
          path: 'location',
          builder: (context, state) => const LocationLogScreen(),
        ),
        // P040 test-infra: debug screen for inspecting the in-memory
        // notification snapshot + firing a pending notification in 2 s.
        // Route is registered unconditionally; the screen itself
        // guards behavior via `debugNotificationsScreenEnabled` and the
        // Settings entry point is only rendered in debug builds.
        GoRoute(
          path: 'notifications-debug',
          builder: (context, state) => const NotificationsDebugScreen(),
        ),
      ],
    ),
  ],
);

/// A commitment's and a matter's page, in its tab and over Dziś alike: with
/// its files and, after a moment in view, one line in the log of openings.
Widget _commitment(String id) => OpeningWatch(
  kind: OpenedKind.commitment,
  id: id,
  child: RoutineDetailScreen(
    routineId: id,
    files: OwnerFilesSection(owner: CommitmentFilesOwner(id)),
  ),
);

Widget _matter(String id) => OpeningWatch(
  kind: OpenedKind.matter,
  id: id,
  child: MatterDetailScreen(
    matterId: id,
    field: ConversationField(matterId: id),
    files: OwnerFilesSection(owner: MatterFilesOwner(id)),
  ),
);
