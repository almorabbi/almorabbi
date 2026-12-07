/// The games index and its paper-cut Montessori studio catalogue contract.
library;

import 'package:almorabbi/core/app_routes.dart';
import 'package:almorabbi/features/games/games_catalog.dart';
import 'package:almorabbi/features/games/shared/paper_game_art.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final locales = {
    'ar': lookupAppLocalizations(const Locale('ar')),
    'en': lookupAppLocalizations(const Locale('en')),
  };

  group('games catalog', () {
    test('lists every game', () {
      expect(kGames.length, 4);
    });

    test('labels and descriptions resolve in both locales', () {
      for (final entry in locales.entries) {
        for (final game in kGames) {
          expect(
            game.label(entry.value),
            isNotEmpty,
            reason: '"${game.id}" has no ${entry.key} label',
          );
          expect(
            game.theme.descriptionForLocale(entry.key),
            isNotEmpty,
            reason: '"${game.id}" has no ${entry.key} description',
          );
        }
      }
    });

    test('every game builds a named route and ids are unique', () {
      final seenIds = <String>{};
      final seenRoutes = <String>{};
      for (final game in kGames) {
        final name = game.route().settings.name;
        expect(name, isNotNull, reason: '"${game.id}" builds an unnamed route');
        expect(seenIds.add(game.id), isTrue, reason: 'duplicate id ${game.id}');
        expect(
          seenRoutes.add(name!),
          isTrue,
          reason: 'two games open the same screen: $name',
        );
      }
    });

    test('the parent quiz is not listed as a child game', () {
      for (final game in kGames) {
        expect(game.id, isNot('quiz_game'));
      }
      for (final game in kGames) {
        expect(game.route().settings.name, isNot('quiz_game'));
      }
    });

    test('every game maps to a distinct paper-cut Montessori studio & theme id',
        () {
      final seenStudios = <MontessoriStudioKind>{};
      for (final game in kGames) {
        expect(game.theme.id, game.id);
        expect(
          game.studioKind,
          MontessoriStudioKind.fromGameId(game.id),
          reason: '"${game.id}" studioKind mismatch',
        );
        expect(
          seenStudios.add(game.studioKind),
          isTrue,
          reason: 'duplicate Montessori studio for ${game.id}',
        );
        expect(
          game.theme.heroEmoji,
          isEmpty,
          reason: '"${game.id}" should use paper-cut art instead of heroEmoji',
        );
      }
    });

    test('every route carries the entry point it was given', () {
      for (final game in kGames) {
        final args = game.route(source: GameSources.lesson).settings.arguments;
        expect(
          args,
          isA<Map>(),
          reason: '"${game.id}" builds a route with no arguments',
        );
        expect(
          (args! as Map)['source'],
          GameSources.lesson,
          reason: '"${game.id}" drops the source it was handed',
        );
      }
    });

    test('a route built without a source is explicitly unknown, not null', () {
      for (final game in kGames) {
        final args = game.route().settings.arguments;
        expect(
          (args! as Map)['source'],
          GameSources.unknown,
          reason: '"${game.id}" defaults to something other than unknown',
        );
      }
    });
  });
}
