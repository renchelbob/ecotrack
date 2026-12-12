import 'dart:async';

import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

sealed class const FriendsState();

final class const FriendsLoading() extends FriendsState;

final class const FriendsLoaded({
  required final FriendsOverviewResponse overview,
  final bool isSendingRequest = false,
  final Set<String> nudgingUserIds = const {},
  final AppError? activeError,
  final String? inlineErrorText,
  final String? feedbackMessage,
}) extends FriendsState {
  FriendsLoaded copyWith({
    FriendsOverviewResponse? overview,
    bool? isSendingRequest,
    Set<String>? nudgingUserIds,
    AppError? activeError,
    String? inlineErrorText,
    String? feedbackMessage,
    bool clearErrors = false,
    bool clearActiveError = false,
    bool clearInlineError = false,
    bool clearFeedback = false,
  }) => FriendsLoaded(
    overview: overview ?? this.overview,
    isSendingRequest: isSendingRequest ?? this.isSendingRequest,
    nudgingUserIds: nudgingUserIds ?? this.nudgingUserIds,
    activeError: (clearErrors || clearActiveError)
        ? null
        : (activeError ?? this.activeError),
    inlineErrorText: (clearErrors || clearInlineError)
        ? null
        : (inlineErrorText ?? this.inlineErrorText),
    feedbackMessage: clearFeedback
        ? null
        : (feedbackMessage ?? this.feedbackMessage),
  );
}

final class const FriendsFailure(final AppError error) extends FriendsState;

final class FriendsCubit(
  final FriendsRepository _friendsRepo, [
  AnalyticsService? analytics,
]) extends Cubit<FriendsState> {
  this : super(const FriendsLoading());

  final AnalyticsService _analytics = analytics ?? NoopAnalyticsService();

  Future<void> load() async {
    if (state is! FriendsLoaded) {
      emit(const FriendsLoading());
    }
    final result = await _friendsRepo.getFriendsOverview();
    if (isClosed) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(FriendsLoaded(overview: value));
      case Err(:final error):
        if (state case final FriendsLoaded loaded) {
          emit(loaded.copyWith(activeError: error));
        } else {
          emit(FriendsFailure(error));
        }
    }
  }

  Future<void> _refreshOverviewSilently() async {
    final result = await _friendsRepo.getFriendsOverview();
    if (isClosed) {
      return;
    }
    if (result case Ok(:final value)) {
      if (state case final FriendsLoaded loaded) {
        emit(loaded.copyWith(overview: value));
      }
    }
  }

  Future<bool> sendRequest(String code) async {
    final current = state;
    if (current is FriendsLoaded) {
      emit(
        current.copyWith(
          isSendingRequest: true,
          clearErrors: true,
          clearFeedback: true,
        ),
      );
    }
    final result = await _friendsRepo.sendFriendRequest(code);
    if (isClosed) {
      return false;
    }
    switch (result) {
      case Ok():
        if (state case final FriendsLoaded loaded) {
          emit(
            loaded.copyWith(
              isSendingRequest: false,
              clearErrors: true,
              feedbackMessage: 'Заявка в друзья отправлена',
            ),
          );
        }
        unawaited(_refreshOverviewSilently());
        return true;
      case Err(:final error):
        if (state case final FriendsLoaded loaded) {
          final isInline = error.clientAction == .showInline;
          emit(
            loaded.copyWith(
              isSendingRequest: false,
              activeError: error,
              inlineErrorText: isInline ? error.uiMessageRu : null,
              clearInlineError: !isInline,
            ),
          );
        }
        return false;
    }
  }

  Future<void> respond(String friendshipId, String action) async {
    final current = state;
    FriendProfileSummary? target;
    var targetIndex = -1;
    if (current is FriendsLoaded) {
      targetIndex = current.overview.incomingRequests.indexWhere(
        (r) => r.friendshipId == friendshipId,
      );
      if (targetIndex >= 0) {
        final selected = current.overview.incomingRequests[targetIndex];
        target = selected;
        final nextIncoming = [...current.overview.incomingRequests]
          ..removeAt(targetIndex);
        final nextFriends = action == 'accept'
            ? [
                if (!current.overview.friends.any(
                  (f) => f.userId == selected.userId,
                ))
                  FriendProfileSummary(
                    friendshipId: selected.friendshipId,
                    userId: selected.userId,
                    displayName: selected.displayName,
                    avatarUrl: selected.avatarUrl,
                    friendCode: selected.friendCode,
                    status: .accepted,
                    currentStreakDays: selected.currentStreakDays,
                    equippedAccessoryCode: selected.equippedAccessoryCode,
                    isStatsVisibleToFriends: selected.isStatsVisibleToFriends,
                    weeklyCo2SavedGrams: selected.weeklyCo2SavedGrams,
                    weeklySteps: selected.weeklySteps,
                    canSendWakeupNudgeToday: selected.canSendWakeupNudgeToday,
                  ),
                ...current.overview.friends,
              ]
            : current.overview.friends;
        emit(
          current.copyWith(
            overview: FriendsOverviewResponse(
              myFriendCode: current.overview.myFriendCode,
              friends: nextFriends,
              incomingRequests: nextIncoming,
              outgoingRequests: current.overview.outgoingRequests,
            ),
            clearErrors: true,
            feedbackMessage: action == 'accept'
                ? 'Заявка принята'
                : 'Заявка отклонена',
          ),
        );
      }
    }

    final result = await _friendsRepo.respondToRequest(friendshipId, action);
    if (isClosed) {
      return;
    }
    switch (result) {
      case Ok():
        unawaited(_refreshOverviewSilently());
      case Err(:final error):
        if (state case final FriendsLoaded loaded) {
          var rolledBackOverview = loaded.overview;
          if (target case final restoredTarget?) {
            final restoredIncoming = [...loaded.overview.incomingRequests];
            if (!restoredIncoming.any((r) => r.friendshipId == friendshipId)) {
              final insertIdx = targetIndex.clamp(0, restoredIncoming.length);
              restoredIncoming.insert(insertIdx, restoredTarget);
            }
            final restoredFriends = action == 'accept'
                ? loaded.overview.friends
                      .where((f) => f.userId != restoredTarget.userId)
                      .toList()
                : loaded.overview.friends;
            rolledBackOverview = FriendsOverviewResponse(
              myFriendCode: loaded.overview.myFriendCode,
              friends: restoredFriends,
              incomingRequests: restoredIncoming,
              outgoingRequests: loaded.overview.outgoingRequests,
            );
          }
          emit(
            loaded.copyWith(
              overview: rolledBackOverview,
              activeError: error,
              clearFeedback: true,
            ),
          );
        }
    }
  }

  Future<void> removeFriend(String userId) async {
    final current = state;
    FriendProfileSummary? removed;
    var removedIndex = -1;
    if (current is FriendsLoaded) {
      removedIndex = current.overview.friends.indexWhere(
        (f) => f.userId == userId,
      );
      if (removedIndex >= 0) {
        removed = current.overview.friends[removedIndex];
        final nextFriends = [...current.overview.friends]
          ..removeAt(removedIndex);
        emit(
          current.copyWith(
            overview: FriendsOverviewResponse(
              myFriendCode: current.overview.myFriendCode,
              friends: nextFriends,
              incomingRequests: current.overview.incomingRequests,
              outgoingRequests: current.overview.outgoingRequests,
            ),
            clearErrors: true,
            feedbackMessage: 'Удалено из друзей',
          ),
        );
      }
    }

    final result = await _friendsRepo.removeFriend(userId);
    if (isClosed) {
      return;
    }
    switch (result) {
      case Ok():
        return;
      case Err(:final error):
        if (state case final FriendsLoaded loaded) {
          var rolledBackOverview = loaded.overview;
          if (removed != null) {
            final restoredFriends = [...loaded.overview.friends];
            if (!restoredFriends.any((f) => f.userId == userId)) {
              final insertIdx = removedIndex.clamp(0, restoredFriends.length);
              restoredFriends.insert(insertIdx, removed);
            }
            rolledBackOverview = FriendsOverviewResponse(
              myFriendCode: loaded.overview.myFriendCode,
              friends: restoredFriends,
              incomingRequests: loaded.overview.incomingRequests,
              outgoingRequests: loaded.overview.outgoingRequests,
            );
          }
          emit(
            loaded.copyWith(
              overview: rolledBackOverview,
              activeError: error,
              clearFeedback: true,
            ),
          );
        }
    }
  }

  Future<void> sendNudge(String userId) async {
    final current = state;
    if (current is! FriendsLoaded) {
      return;
    }
    final nextNudging = {...current.nudgingUserIds, userId};
    final optimisticFriends = _setFriendCanNudge(
      current.overview.friends,
      userId,
      canNudge: false,
    );
    emit(
      current.copyWith(
        overview: FriendsOverviewResponse(
          myFriendCode: current.overview.myFriendCode,
          friends: optimisticFriends,
          incomingRequests: current.overview.incomingRequests,
          outgoingRequests: current.overview.outgoingRequests,
        ),
        nudgingUserIds: nextNudging,
        clearErrors: true,
        feedbackMessage: 'Уведомление «Разбудить зверька» отправлено!',
      ),
    );

    final result = await _friendsRepo.sendWakeupNudge(userId);
    if (isClosed) {
      return;
    }
    final latest = state;
    if (latest is! FriendsLoaded) {
      return;
    }
    final updatedNudging = {...latest.nudgingUserIds}..remove(userId);
    switch (result) {
      case Ok():
        _analytics.trackFriendNudgeSent();
        emit(
          latest.copyWith(
            overview: FriendsOverviewResponse(
              myFriendCode: latest.overview.myFriendCode,
              friends: _setFriendCanNudge(
                latest.overview.friends,
                userId,
                canNudge: false,
              ),
              incomingRequests: latest.overview.incomingRequests,
              outgoingRequests: latest.overview.outgoingRequests,
            ),
            nudgingUserIds: updatedNudging,
          ),
        );
      case Err(:final error):
        emit(
          latest.copyWith(
            overview: FriendsOverviewResponse(
              myFriendCode: latest.overview.myFriendCode,
              friends: _setFriendCanNudge(
                latest.overview.friends,
                userId,
                canNudge: true,
              ),
              incomingRequests: latest.overview.incomingRequests,
              outgoingRequests: latest.overview.outgoingRequests,
            ),
            nudgingUserIds: updatedNudging,
            activeError: error,
            clearFeedback: true,
          ),
        );
    }
  }

  static List<FriendProfileSummary> _setFriendCanNudge(
    List<FriendProfileSummary> friends,
    String userId, {
    required bool canNudge,
  }) => friends
      .map(
        (f) => f.userId == userId
            ? FriendProfileSummary(
                friendshipId: f.friendshipId,
                userId: f.userId,
                displayName: f.displayName,
                avatarUrl: f.avatarUrl,
                friendCode: f.friendCode,
                status: f.status,
                currentStreakDays: f.currentStreakDays,
                equippedAccessoryCode: f.equippedAccessoryCode,
                isStatsVisibleToFriends: f.isStatsVisibleToFriends,
                weeklyCo2SavedGrams: f.weeklyCo2SavedGrams,
                weeklySteps: f.weeklySteps,
                canSendWakeupNudgeToday: canNudge,
              )
            : f,
      )
      .toList();

  void clearBanner() {
    if (state case final FriendsLoaded loaded) {
      emit(loaded.copyWith(clearActiveError: true, clearFeedback: true));
    }
  }

  void clearError({bool clearInline = false}) {
    if (state case final FriendsLoaded loaded) {
      emit(
        loaded.copyWith(
          clearActiveError: true,
          clearInlineError: clearInline,
          clearFeedback: true,
        ),
      );
    }
  }
}
