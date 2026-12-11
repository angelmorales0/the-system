enum EngineChecks {
    static func run() -> [String] {
        PenaltyQuests.choiceOverride = .run
        // Most checks test the run and day sequences: burpees by default and weekend rests come later, on their own.
        RunBurpees.byDefault = false
        RestDays.automaticWeekends = false
        let hold = PenaltyHold.firstDay
        PenaltyHold.firstDay = ""
        let ruleProblems = PenaltyQuests.check() + VerificationFixtures.check() + QuestGenerationRules.check() + IntegrationRules.check() + PenaltyRules.check() + RecoveryLevel.check()
            + StrengthLevel.check() + EnduranceLevel.check() + IntelligenceLevel.check()
            + AgilityLevel.check() + FocusLevel.check() + FinanceLevel.check() + StatLevelSet.check() + StatTargets.check() + FocusTracking.check() + MacScreenClient.check()
            + HiddenQuestRules.check() + RecoveryHolidayRules.check()
            + DailyStretch.check() + StretchSplit.check() + TrainingDay.check() + ModePicker.checkFixtures() + GymSplit.check() + ScreenTimeRules.check()
            + NoGymDayRules.check() + PenaltyDecay.check() + RestScore.check() + SecretStore.check() + SecretSeed.check() + ConnectionStatusStore.check() + ConnectionAlerts.check() + LevelAlerts.check()
            + HevyClient.check() + OAuthClient.check() + StravaClient.check() + WhoopClient.check() + CodeforcesClient.check() + MonkeytypeClient.check() + MercuryClient.check()
            + TrainingHistory.check() + HitPoints.check() + Fatigue.check()
            + AgilityHevy.check() + WhoopRecovery.check() + EnduranceEfforts.check() + ZoneTwo.check() + StatInputLoader.check()
            + EndedDayRules.check() + WorkoutClaimRules.check() + RebuiltRowRules.check() + PlanAndLockRules.check()
            + HevyRoutine.check() + HabitRules.check() + HabitEditor.check() + RunBurpees.check() + DailySteps.check() + DailyCalories.check() + DailyFiveK.check() + BurpeeTarget.check() + DailyContract.check() + DailyLines.check()
        RunBurpees.byDefault = true
        RestDays.automaticWeekends = true
        let defaultProblems = RestRules.check() + RunBurpees.defaultCheck()
        PenaltyHold.firstDay = hold
        PenaltyQuests.choiceOverride = nil
        return ruleProblems + defaultProblems + PenaltyHold.check() + DayClockRules.check()
    }
}
