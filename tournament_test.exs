Code.require_file("tournament.exs", __DIR__)
ExUnit.start()

defmodule QuizTournamentTest do
  use ExUnit.Case, async: true

  defp room(bank \\ %{1 => 2, 2 => 1, 3 => 4, 4 => 3}, opts \\ []) do
    {:ok, pid} = QuizTournament.start_link(bank, opts)
    pid
  end

  defp register(pid, names) do
    Enum.each(names, fn name -> assert {:ok, _} = QuizTournament.register(pid, name) end)
    pid
  end

  defp play(pid, ids) do
    assert {:ok, _} = QuizTournament.start_round(pid, ids)
    pid
  end

  test "question bank coverage separates available, active and closed questions by category" do
    pid = room(%{1 => %{correct: 2, category: "Ciência"},
                 2 => %{correct: 1, category: "Arte"},
                 3 => %{correct: 4, category: "Ciência"}})
    assert :ok = QuizTournament.add_question(pid, 4, %{correct: 3, category: "  Arte  "})
    assert QuizTournament.question_bank_coverage(pid) == [
      %{category: "Arte", total: 2, available: 2, active: 0, closed: 0},
      %{category: "Ciência", total: 2, available: 2, active: 0, closed: 0}]
    register(pid, ["Equipe fictícia"]) |> play([1, 2])
    assert :ok = QuizTournament.pause(pid)
    before = :sys.get_state(pid)
    assert QuizTournament.question_bank_coverage(pid) == [
      %{category: "Arte", total: 2, available: 1, active: 1, closed: 0},
      %{category: "Ciência", total: 2, available: 1, active: 1, closed: 0}]
    assert :sys.get_state(pid) == before
    assert {:ok, _} = QuizTournament.close_round(pid)
    play(pid, [3, 4])
    assert QuizTournament.question_bank_coverage(pid) == [
      %{category: "Arte", total: 2, available: 0, active: 1, closed: 1},
      %{category: "Ciência", total: 2, available: 0, active: 1, closed: 1}]
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert QuizTournament.question_bank_coverage(pid) == [
      %{category: "Arte", total: 2, available: 0, active: 0, closed: 2},
      %{category: "Ciência", total: 2, available: 0, active: 0, closed: 2}]
  end

  test "tournament aggregate counts closed rounds only without identities or mutation" do
    pid = room() |> register(["A", "B"])
    assert QuizTournament.tournament_totals(pid) ==
      %{rounds: 0, questions: 0, possible: 0, submitted: 0, correct: 0, wrong: 0, remaining: 0}
    play(pid, [1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "B", 1, 1)
    assert {:ok, _} = QuizTournament.close_round(pid)
    play(pid, [2, 3])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 2, 1)
    assert QuizTournament.tournament_totals(pid) ==
      %{rounds: 1, questions: 1, possible: 2, submitted: 2, correct: 1, wrong: 1, remaining: 0}
    assert {:ok, _} = QuizTournament.close_round(pid)
    before = :sys.get_state(pid)
    assert QuizTournament.tournament_totals(pid) ==
      %{rounds: 2, questions: 3, possible: 6, submitted: 3, correct: 2, wrong: 1, remaining: 3}
    assert :sys.get_state(pid) == before
  end

  test "malformed round lists do not terminate the room or discard its registrations" do
    pid = room() |> register(["Azul", "Verde"])
    before = :sys.get_state(pid)
    for invalid <- [[1 | 2], [1, 2 | :invalid], [1, "2"], [], :invalid] do
      assert {:error, :invalid_round} = QuizTournament.start_round(pid, invalid)
      assert Process.alive?(pid)
      assert :sys.get_state(pid) == before
    end
    assert {:ok, 1} = QuizTournament.start_round(pid, [2, 1])
    assert {:ok, %{number: 1, submissions: 0}} = QuizTournament.close_round(pid, 1)
    after_close = :sys.get_state(pid)
    assert {:error, :invalid_round} = QuizTournament.start_round(pid, [3 | :invalid])
    assert :sys.get_state(pid) == after_close
    assert {:ok, 2} = QuizTournament.start_round(pid, [3])
  end

  test "conditional completion preserves a partial round including while paused" do
    pid = room() |> register(["Azul", "Verde"]) |> play([1, 2])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 1, 2)
    assert :ok = QuizTournament.pause(pid)
    before = :sys.get_state(pid)
    assert {:error, :round_incomplete} = QuizTournament.close_complete_round(pid, 1)
    assert {:error, :round_mismatch} = QuizTournament.close_complete_round(pid, 2)
    for invalid <- [0, "1", -1, nil] do
      assert {:error, :invalid_round_number} = QuizTournament.close_complete_round(pid, invalid)
    end
    assert :sys.get_state(pid) == before
    assert QuizTournament.history(pid) == []
    assert QuizTournament.round_totals(pid) ==
             {:ok, %{number: 1, paused: true, question_count: 2, team_count: 2, submitted: 1, remaining: 3}}
    assert :ok = QuizTournament.resume(pid)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 2, 4)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Verde", 1, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Verde", 2, 1)
    assert :ok = QuizTournament.pause(pid)
    assert {:ok, %{number: 1, submissions: 4}} = QuizTournament.close_complete_round(pid, 1)
    assert {:error, :no_active_round} = QuizTournament.close_complete_round(pid, 1)
    assert {:ok, 2} = QuizTournament.start_round(pid, [3])
    assert {:error, :round_mismatch} = QuizTournament.close_complete_round(pid, 1)
    assert {:error, :round_incomplete} = QuizTournament.close_complete_round(pid, 2)
    # The original explicit close still permits intentional blank answers.
    assert {:ok, %{number: 2, submissions: 0}} = QuizTournament.close_round(pid, 2)
  end

  test "simultaneous completion requests close a fully answered round only once" do
    pid = room() |> register(["Azul"]) |> play([1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 1, 2)
    results =
      1..8
      |> Task.async_stream(fn _ -> QuizTournament.close_complete_round(pid, 1) end)
      |> Enum.map(fn {:ok, result} -> result end)
    assert Enum.count(results, &match?({:ok, %{number: 1, submissions: 1}}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :no_active_round})) == 7
    assert [%{number: 1}] = QuizTournament.history(pid)
    assert [%{points: 10}] = QuizTournament.leaderboard(pid)
  end

  test "internal diagnostic event retention is bounded and has no team identity" do
    pid = room()
    name = "Synthetic retired team"
    for _ <- 1..600 do
      assert {:ok, ^name} = QuizTournament.register(pid, name)
      assert :ok = QuizTournament.unregister(pid, name)
    end
    state = :sys.get_state(pid)
    events = if is_list(state.events), do: Enum.reverse(state.events), else: :queue.to_list(state.events)
    assert length(events) == 1024
    assert Enum.map(events, & &1.sequence) == Enum.to_list(177..1200)
    assert Enum.all?(events, &(Map.keys(&1) |> Enum.sort() == [:kind, :sequence]))
    refute inspect(events) =~ name
    assert QuizTournament.status(pid).teams == 0
    assert QuizTournament.history(pid) == []
    register(pid, ["A"])
    play(pid, [1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
    assert {:ok, %{submissions: 1}} = QuizTournament.close_round(pid)
    assert [%{points: 10}] = QuizTournament.leaderboard(pid)
    final = :sys.get_state(pid)
    assert :queue.len(final.events) == 1024
    assert {:value, %{sequence: 1204, kind: :round_closed}} = :queue.peek_r(final.events)
  end

  test "reports one completed round while keeping active answers private" do
    pid = room() |> register(["Azul"]) |> play([1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 1, 2)
    assert {:error, :round_not_closed} = QuizTournament.round_report(pid, 1)
    assert {:ok, first} = QuizTournament.close_round(pid)
    assert {:ok, 2} = QuizTournament.start_round(pid, [2])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 2, 3)
    assert {:ok, ^first} = QuizTournament.round_report(pid, 1)
    assert {:error, :round_not_closed} = QuizTournament.round_report(pid, 2)
    assert {:error, :unknown_round} = QuizTournament.round_report(pid, 3)
    assert {:error, :invalid_round} = QuizTournament.round_report(pid, "1")
    assert [^first] = QuizTournament.history(pid)
    assert %{active_round: 2, submissions: 1} = QuizTournament.status(pid)
  end

  test "lists only the unused question IDs in sorted order" do
    pid = room(%{9 => 2, 3 => 1, 5 => 4}) |> register(["Azul"])
    assert QuizTournament.remaining_question_ids(pid) == [3, 5, 9]

    assert {:ok, 1} = QuizTournament.start_round(pid, [5, 9])
    assert :ok = QuizTournament.pause(pid)
    assert QuizTournament.question_ids(pid) == [3, 5, 9]
    assert QuizTournament.remaining_question_ids(pid) == [3]

    assert :ok = QuizTournament.resume(pid)
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert QuizTournament.remaining_question_ids(pid) == [3]

    assert {:error, :question_already_used} = QuizTournament.start_round(pid, [3, 5])
    assert QuizTournament.remaining_question_ids(pid) == [3]
    assert {:ok, 2} = QuizTournament.start_round(pid, [3])
    assert QuizTournament.remaining_question_ids(pid) == []
  end

  test "shows active round progress without choices, scores, or side effects" do
    pid = room() |> register(["Verde", "Azul", "Cinza"])
    assert {:error, :no_active_round} = QuizTournament.round_progress(pid)
    assert {:ok, 1} = QuizTournament.start_round(pid, [3, 1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Verde", 3, 1)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 1, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Azul", 3, 4)
    assert {:error, :already_answered} = QuizTournament.submit(pid, "Verde", 3, 2)

    expected = %{
      number: 1, paused: false, question_count: 2,
      teams: [
        %{name: "Azul", submitted: 2, remaining: 0},
        %{name: "Cinza", submitted: 0, remaining: 2},
        %{name: "Verde", submitted: 1, remaining: 1}
      ]
    }
    status = QuizTournament.status(pid)
    assert QuizTournament.round_progress(pid) == {:ok, expected}
    assert QuizTournament.status(pid) == status
    assert QuizTournament.history(pid) == []
    assert Enum.all?(QuizTournament.leaderboard(pid), &(&1.points == 0))

    assert :ok = QuizTournament.pause(pid)
    assert QuizTournament.round_progress(pid) == {:ok, %{expected | paused: true}}
    assert :ok = QuizTournament.resume(pid)
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert {:error, :no_active_round} = QuizTournament.round_progress(pid)
  end

  test "a delayed request cannot close or score the next round" do
    pid = room() |> register(["EquipeFicticia"])
    assert {:ok, 1} = QuizTournament.start_round(pid, [1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "EquipeFicticia", 1, 2)
    assert {:ok, %{number: 1}} = QuizTournament.close_round(pid, 1)
    assert {:error, :no_active_round} = QuizTournament.close_round(pid, 1)

    assert {:ok, 2} = QuizTournament.start_round(pid, [2])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "EquipeFicticia", 2, 1)
    before = {
      QuizTournament.round_progress(pid), QuizTournament.status(pid),
      QuizTournament.leaderboard(pid), QuizTournament.history(pid)
    }

    assert {:error, :round_mismatch} = QuizTournament.close_round(pid, 1)
    assert {:error, :invalid_round_number} = QuizTournament.close_round(pid, 0)
    assert {:error, :invalid_round_number} = QuizTournament.close_round(pid, "2")
    assert before == {
      QuizTournament.round_progress(pid), QuizTournament.status(pid),
      QuizTournament.leaderboard(pid), QuizTournament.history(pid)
    }

    assert :ok = QuizTournament.pause(pid)
    assert {:ok, %{number: 2, submissions: 1}} = QuizTournament.close_round(pid, 2)
    assert Enum.map(QuizTournament.history(pid), & &1.number) == [1, 2]
    assert [%{answered: 2}] = QuizTournament.leaderboard(pid)
    assert {:ok, 3} = QuizTournament.start_round(pid, [3])
    assert {:ok, %{number: 3}} = QuizTournament.close_round(pid)
  end

  test "delayed pause and resume commands leave a different round untouched" do
    pid = room() |> register(["EquipeFicticia"])
    assert {:error, :no_active_round} = QuizTournament.pause(pid, 1)
    assert {:ok, 1} = QuizTournament.start_round(pid, [1])
    assert :ok = QuizTournament.pause(pid, 1)
    assert :ok = QuizTournament.resume(pid, 1)
    assert {:ok, %{number: 1}} = QuizTournament.close_round(pid, 1)

    assert {:ok, 2} = QuizTournament.start_round(pid, [2])
    before = {QuizTournament.round_progress(pid), QuizTournament.status(pid)}
    assert {:error, :round_mismatch} = QuizTournament.pause(pid, 1)
    assert {:error, :invalid_round_number} = QuizTournament.pause(pid, 0)
    assert before == {QuizTournament.round_progress(pid), QuizTournament.status(pid)}

    assert :ok = QuizTournament.pause(pid, 2)
    paused = {QuizTournament.round_progress(pid), QuizTournament.status(pid)}
    assert {:error, :round_mismatch} = QuizTournament.resume(pid, 1)
    assert {:error, :invalid_round_number} = QuizTournament.resume(pid, "2")
    assert paused == {QuizTournament.round_progress(pid), QuizTournament.status(pid)}
    assert {:error, :round_paused} = QuizTournament.submit(pid, "EquipeFicticia", 2, 1)

    assert :ok = QuizTournament.resume(pid, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "EquipeFicticia", 2, 1)
    assert {:ok, %{number: 2, submissions: 1}} = QuizTournament.close_round(pid, 2)
  end

  describe "question bank validation" do
    test "requires a nonempty question map" do
      assert {:error, :empty_bank} = QuizTournament.normalize_bank(%{})
      assert {:error, :invalid_bank} = QuizTournament.normalize_bank([])
    end

    test "rejects question ids that are not positive integers" do
      assert {:error, :invalid_question_id} = QuizTournament.normalize_bank(%{0 => 2})
      assert {:error, :invalid_question_id} = QuizTournament.normalize_bank(%{"1" => 2})
      assert {:error, :invalid_question_id} = QuizTournament.normalize_bank(%{-5 => 2})
    end

    test "validates the four possible answers" do
      for choice <- [0, 5, -1, 2.5, nil, "1"] do
        assert {:error, :invalid_correct_choice} =
          QuizTournament.normalize_bank(%{1 => choice})
      end
    end

    test "validates points and categories" do
      for points <- [0, 101, -10, 1.5, nil] do
        assert {:error, :invalid_points} =
          QuizTournament.normalize_bank(%{1 => %{correct: 1, points: points}})
      end
      assert {:error, :invalid_category} =
        QuizTournament.normalize_bank(%{1 => %{correct: 1, category: " "}})
      assert {:error, :invalid_category} =
        QuizTournament.normalize_bank(%{1 => %{correct: 1, category: 12}})
      assert {:error, :invalid_category} =
        QuizTournament.normalize_bank(%{1 => %{correct: 1, category: <<255>>}})
    end

    test "normalizes defaults and trims categories" do
      assert {:ok, bank} = QuizTournament.normalize_bank(%{
        1 => 2, 2 => %{correct: 3, points: 20, category: " História "}
      })
      assert bank[1] == %{correct: 2, points: 10, category: "Geral"}
      assert bank[2] == %{correct: 3, points: 20, category: "História"}
    end

    test "enforces a finite question limit" do
      too_many = Map.new(1..501, &{&1, 1})
      assert {:error, :too_many_questions} = QuizTournament.normalize_bank(too_many)
    end

    test "enforces a finite team limit" do
      assert {:error, :invalid_team_limit} =
        QuizTournament.start_link(%{1 => 2}, max_teams: 0)
      assert {:error, :invalid_team_limit} =
        QuizTournament.start_link(%{1 => 2}, max_teams: 501)
      assert {:error, :invalid_team_limit} =
        QuizTournament.start_link(%{1 => 2}, max_teams: "100")
    end
  end

  test "bounds UTF-8 bytes in team names independently of graphemes" do
    # Combining marks can form one grapheme while occupying hundreds of bytes.
    oversized = "a" <> String.duplicate("\u0301", 160)
    assert String.length(oversized) == 1
    assert byte_size(oversized) == 321

    pid = room()
    assert {:error, :invalid_team} = QuizTournament.register(pid, oversized)
    assert QuizTournament.status(pid).teams == 0
    name = String.duplicate("🚲", 80)
    assert {:ok, ^name} = QuizTournament.register(pid, " " <> name <> " ")
  end

  test "bounds UTF-8 bytes in categories independently of graphemes" do
    pid = room()
    oversized = "a" <> String.duplicate("\u0301", 120)
    assert String.length(oversized) == 1
    assert byte_size(oversized) == 241
    assert {:error, :invalid_category} =
      QuizTournament.add_question(pid, 5, %{correct: 2, category: oversized})
    assert QuizTournament.question_ids(pid) == [1, 2, 3, 4]
    category = String.duplicate("🚲", 60)
    assert :ok = QuizTournament.add_question(pid, 5, %{correct: 2, category: " " <> category <> " "})
    assert {:ok, [5]} = QuizTournament.remaining_question_ids(pid, category)
  end

  describe "registration" do
    test "registers normalized names" do
      pid = room()
      assert {:ok, "Azul"} = QuizTournament.register(pid, " Azul ")
      assert {:error, :already_registered} = QuizTournament.register(pid, "Azul")
      assert QuizTournament.status(pid).teams == 1
    end

    test "rejects blank, oversized and nonstring names" do
      pid = room()
      for name <- ["", "  ", String.duplicate("a", 81), nil, 22, <<255>>] do
        assert {:error, :invalid_team} = QuizTournament.register(pid, name)
      end
      assert QuizTournament.status(pid).teams == 0
    end

    test "honors configured team capacity" do
      pid = room(%{1 => 2}, max_teams: 2)
      assert {:ok, "A"} = QuizTournament.register(pid, "A")
      assert {:ok, "B"} = QuizTournament.register(pid, "B")
      assert {:error, :team_limit} = QuizTournament.register(pid, "C")
    end

    test "unregisters only known teams before a round" do
      pid = room() |> register(["A"])
      assert {:error, :unknown_team} = QuizTournament.unregister(pid, "B")
      assert :ok = QuizTournament.unregister(pid, "A")
      assert QuizTournament.status(pid).teams == 0
    end

    test "locks team membership once a round begins" do
      pid = room() |> register(["A"]) |> play([1])
      assert {:error, :registration_closed} = QuizTournament.register(pid, "B")
      assert {:error, :registration_closed} = QuizTournament.unregister(pid, "A")
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:error, :registration_closed} = QuizTournament.register(pid, "B")
    end
  end

  describe "round management" do
    test "cannot start without registered teams" do
      assert {:error, :no_teams} = QuizTournament.start_round(room(), [1])
    end

    test "rejects empty and malformed rounds" do
      pid = room() |> register(["A"])
      for ids <- [[], nil, 1, ["1"], [1, "2"]] do
        assert {:error, :invalid_round} = QuizTournament.start_round(pid, ids)
      end
    end

    test "rejects duplicates and unknown questions" do
      pid = room() |> register(["A"])
      assert {:error, :duplicate_round_question} =
        QuizTournament.start_round(pid, [1, 1])
      assert {:error, :unknown_question} =
        QuizTournament.start_round(pid, [1, 99])
    end

    test "cannot overlap rounds or reuse questions" do
      pid = room() |> register(["A"])
      assert {:ok, 1} = QuizTournament.start_round(pid, [1])
      assert {:error, :round_already_open} = QuizTournament.start_round(pid, [2])
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:error, :question_already_used} = QuizTournament.start_round(pid, [1])
      assert {:ok, 2} = QuizTournament.start_round(pid, [2])
    end

    test "tracks active and completed rounds" do
      pid = room() |> register(["A"])
      assert QuizTournament.status(pid).active_round == nil
      assert {:ok, 1} = QuizTournament.start_round(pid, [1, 2])
      assert QuizTournament.status(pid).active_round == 1
      assert QuizTournament.status(pid).used_questions == 2
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert QuizTournament.status(pid).completed_rounds == 1
      assert QuizTournament.status(pid).active_round == nil
    end

    test "supports pause and resume with explicit errors" do
      pid = room() |> register(["A"])
      assert {:error, :no_active_round} = QuizTournament.pause(pid)
      assert {:error, :no_active_round} = QuizTournament.resume(pid)
      play(pid, [1])
      assert {:error, :not_paused} = QuizTournament.resume(pid)
      assert :ok = QuizTournament.pause(pid)
      assert QuizTournament.status(pid).paused
      assert {:error, :already_paused} = QuizTournament.pause(pid)
      assert {:error, :round_paused} = QuizTournament.submit(pid, "A", 1, 2)
      assert :ok = QuizTournament.resume(pid)
      refute QuizTournament.status(pid).paused
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
    end

    test "closes a paused round without losing submitted answers" do
      pid = room() |> register(["A"]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert :ok = QuizTournament.pause(pid)
      assert {:ok, summary} = QuizTournament.close_round(pid)
      assert summary.submissions == 1
      assert QuizTournament.status(pid).paused == false
    end

    test "can add questions before play and locks bank afterward" do
      pid = room()
      assert :ok = QuizTournament.add_question(pid, 8,
        %{correct: 4, points: 25, category: "Música"})
      assert 8 in QuizTournament.question_ids(pid)
      assert {:error, :duplicate_question} = QuizTournament.add_question(pid, 8, 4)
      assert {:error, :invalid_points} =
        QuizTournament.add_question(pid, 9, %{correct: 2, points: -1})
      register(pid, ["A"])
      play(pid, [8])
      assert {:error, :bank_locked} = QuizTournament.add_question(pid, 9, 1)
    end
  end

  describe "answer submission" do
    test "does not accept submissions outside rounds" do
      pid = room() |> register(["A"])
      assert {:error, :no_active_round} = QuizTournament.submit(pid, "A", 1, 2)
    end

    test "checks team, question and choice" do
      pid = room() |> register(["A"]) |> play([1])
      assert {:error, :unknown_team} = QuizTournament.submit(pid, "B", 1, 2)
      assert {:error, :question_not_in_round} = QuizTournament.submit(pid, "A", 2, 1)
      for choice <- [0, 5, "2", nil] do
        assert {:error, :invalid_choice} = QuizTournament.submit(pid, "A", 1, choice)
      end
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
    end

    test "one submission per team and question" do
      pid = room() |> register(["A", "B"]) |> play([1, 2])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert {:error, :already_answered} = QuizTournament.submit(pid, "A", 1, 1)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "B", 1, 2)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 2, 1)
      assert QuizTournament.status(pid).submissions == 3
    end

    test "answers are not scored before round closure" do
      pid = room() |> register(["A"]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert hd(QuizTournament.leaderboard(pid)).points == 0
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert hd(QuizTournament.leaderboard(pid)).points == 10
    end

    test "unanswered questions do not count as wrong answers" do
      pid = room() |> register(["A"]) |> play([1, 2])
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:ok, team} = QuizTournament.team_report(pid, "A")
      assert team.answered == 0
      assert team.wrong == 0
      assert team.rounds == 1
    end
  end

  describe "scoring and analytics" do
    test "awards base points and bounded streak bonuses" do
      pid = room(%{1 => 1, 2 => 1, 3 => 1, 4 => 1, 5 => 1})
      register(pid, ["A"])
      play(pid, [1, 2, 3, 4, 5])
      for id <- 1..5 do
        assert {:ok, :recorded} = QuizTournament.submit(pid, "A", id, 1)
      end
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:ok, team} = QuizTournament.team_report(pid, "A")
      assert team.points == 68
      assert team.correct == 5
      assert team.best_streak == 5
    end

    test "wrong answers break streaks" do
      pid = room(%{1 => 1, 2 => 1, 3 => 1}) |> register(["A"]) |> play([1, 2, 3])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 1)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 2, 2)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 3, 1)
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:ok, team} = QuizTournament.team_report(pid, "A")
      assert team.points == 20
      assert team.wrong == 1
      assert team.streak == 1
    end

    test "custom points and categories are reflected in reports" do
      bank = %{1 => %{correct: 2, points: 30, category: "História"},
        2 => %{correct: 4, points: 15, category: "Geografia"}}
      pid = room(bank) |> register(["A"]) |> play([1, 2])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 2, 4)
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:ok, team} = QuizTournament.team_report(pid, "A")
      assert team.points == 47
      assert team.by_category["História"].points == 30
      assert team.by_category["Geografia"].points == 17
      assert QuizTournament.category_stats(pid)["Geografia"].correct == 1
    end

    test "orders leaderboard by points, correct answers and name" do
      pid = room() |> register(["Z", "B", "A"]) |> play([1, 2])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "B", 1, 2)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "Z", 1, 1)
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert Enum.map(QuizTournament.leaderboard(pid), & &1.name) == ["A", "B", "Z"]
      assert Enum.map(QuizTournament.leaderboard(pid), & &1.rank) == [1, 2, 3]
    end

    test "category totals include all teams" do
      bank = %{1 => %{correct: 2, category: "Matemática"}}
      pid = room(bank) |> register(["A", "B"]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert {:ok, :recorded} = QuizTournament.submit(pid, "B", 1, 1)
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert QuizTournament.category_stats(pid)["Matemática"] ==
        %{answered: 2, correct: 1, points: 10}
    end

    test "history retains closed round order and answer details" do
      pid = room() |> register(["A"])
      play(pid, [1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert {:ok, first} = QuizTournament.close_round(pid)
      play(pid, [2])
      assert {:ok, second} = QuizTournament.close_round(pid)
      assert Enum.map(QuizTournament.history(pid), & &1.number) == [1, 2]
      assert first.submissions == 1
      assert second.submissions == 0
      assert hd(first.details).correct == true
      assert hd(second.details).choice == nil
    end

    test "scores in question order and preserves all exported rows" do
      bank = %{
        1 => %{correct: 2, points: 20, category: "Letras"},
        2 => %{correct: 1, points: 30, category: "Formas"},
        3 => %{correct: 4, points: 10, category: "Cores"}
      }
      pid = room(bank) |> register(["Verde", "Cinza", "Azul"]) |> play([3, 1, 2])
      for {team, id, choice} <- [
        {"Verde", 2, 1}, {"Azul", 1, 2}, {"Verde", 1, 3},
        {"Azul", 3, 4}, {"Verde", 3, 4}
      ] do
        assert {:ok, :recorded} = QuizTournament.submit(pid, team, id, choice)
      end

      assert {:ok, round} = QuizTournament.close_round(pid)
      assert round.questions == [3, 1, 2]
      assert round.submissions == 5
      expected = [
        {"Azul", 3, 4, true, 10, "Cores"},
        {"Azul", 1, 2, true, 22, "Letras"},
        {"Azul", 2, nil, false, 0, "Formas"},
        {"Cinza", 3, nil, false, 0, "Cores"},
        {"Cinza", 1, nil, false, 0, "Letras"},
        {"Cinza", 2, nil, false, 0, "Formas"},
        {"Verde", 3, 4, true, 10, "Cores"},
        {"Verde", 1, 3, false, 0, "Letras"},
        {"Verde", 2, 1, true, 30, "Formas"}
      ]
      assert round.details == Enum.map(expected, fn {team, id, choice, correct, points, category} ->
        %{team: team, question: id, choice: choice, correct: correct, points: points,
          category: category}
      end)
      assert QuizTournament.history(pid) == [round]
      assert QuizTournament.leaderboard(pid) == [
        %{rank: 1, name: "Verde", points: 40, correct: 2, answered: 3, best_streak: 1},
        %{rank: 2, name: "Azul", points: 32, correct: 2, answered: 2, best_streak: 2},
        %{rank: 3, name: "Cinza", points: 0, correct: 0, answered: 0, best_streak: 0}
      ]
      assert QuizTournament.export_csv(pid) == """
      team,points,correct,wrong,answered,best_streak,rounds
      Verde,40,2,1,3,1,1
      Azul,32,2,0,2,2,1
      Cinza,0,0,0,0,0,1
      """
      assert QuizTournament.export_answers_csv(pid) == """
      round,team,question,choice,correct,points,category
      1,Azul,3,4,true,10,Cores
      1,Azul,1,2,true,22,Letras
      1,Azul,2,,false,0,Formas
      1,Cinza,3,,false,0,Cores
      1,Cinza,1,,false,0,Letras
      1,Cinza,2,,false,0,Formas
      1,Verde,3,4,true,10,Cores
      1,Verde,1,3,false,0,Letras
      1,Verde,2,1,true,30,Formas
      """
    end

    test "unknown team reports return an error" do
      pid = room()
      assert {:error, :unknown_team} = QuizTournament.team_report(pid, "Missing")
      assert {:error, :invalid_team} = QuizTournament.team_report(pid, "")
    end
  end

  test "rejects terminal controls and non-keyword options without changing room" do
    assert {:error, :invalid_options} = QuizTournament.start_link(%{1 => 2}, [:bad])
    assert {:error, :invalid_category} = QuizTournament.normalize_question(1, %{correct: 2, category: "Fictícia\u009B"})
    pid = room()
    for name <- ["A\u001B[31m", "A\u009B31m", "A\u0000B", "A\u007FB"] do
      assert {:error, :invalid_team} = QuizTournament.register(pid, name)
    end
    assert QuizTournament.status(pid).teams == 0
    assert {:ok, "Azul 🚲"} = QuizTournament.register(pid, "Azul 🚲")
  end

  test "Unicode separators inside labels are rejected without changing tournament state" do
    pid = room()
    before = :sys.get_state(pid)
    for separator <- ["\u2028", "\u2029"] do
      label = "A" <> separator <> "B"
      assert {:error, :invalid_team} = QuizTournament.register(pid, label)
      assert {:error, :invalid_team} = QuizTournament.team_report(pid, label)
      assert {:error, :invalid_category} =
        QuizTournament.add_question(pid, 5, %{correct: 1, category: label})
      assert {:error, :invalid_category} = QuizTournament.remaining_question_ids(pid, label)
      assert :sys.get_state(pid) == before
    end
    assert {:ok, "Azul 🚲"} = QuizTournament.register(pid, "\u2028Azul 🚲\u2029")
    assert :ok = QuizTournament.add_question(pid, 5, %{correct: 1, category: "\u2028Fictício\u2029"})
    assert {:ok, [5]} = QuizTournament.remaining_question_ids(pid, "Fictício")
  end

  describe "CSV exports" do
    test "exports a stable header even without registered teams" do
      pid = room()
      assert QuizTournament.export_csv(pid) ==
        "team,points,correct,wrong,answered,best_streak,rounds\n"
      assert QuizTournament.export_answers_csv(pid) ==
        "round,team,question,choice,correct,points,category\n"
    end

    test "escapes commas and double quotes" do
      pid = room() |> register(["A,\"B\""]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A,\"B\"", 1, 2)
      assert {:ok, _} = QuizTournament.close_round(pid)
      csv = QuizTournament.export_csv(pid)
      assert String.contains?(csv, "\"A,\"\"B\"\"\"")
      assert String.contains?(QuizTournament.export_answers_csv(pid), "\"A,\"\"B\"\"\"")
    end

    test "neutralizes spreadsheet formulas in names" do
      pid = room() |> register(["=1+1", "@SUM(A1)", "+SUM(A1)"])
      csv = QuizTournament.export_csv(pid)
      assert String.contains?(csv, "'=1+1")
      assert String.contains?(csv, "'@SUM(A1)")
      assert String.contains?(csv, "'+SUM(A1)")
    end

    test "neutralizes BOM and fullwidth formula prefixes in both exports" do
      pid = room(%{1 => %{correct: 2, category: "\uFEFF ＝1+1"}})
        |> register(["\uFEFF =1+1", "＋2"]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "＋2", 1, 2)
      assert {:ok, _} = QuizTournament.close_round(pid)
      for prefix <- ["'\uFEFF =1+1", "'＋2"] do
        assert String.contains?(QuizTournament.export_csv(pid), prefix)
        assert String.contains?(QuizTournament.export_answers_csv(pid), prefix)
      end
      assert String.contains?(QuizTournament.export_answers_csv(pid), "'\uFEFF ＝1+1")
    end

    test "exports only the requested closed round and never an active or paused round" do
      pid = room() |> register(["A,B"]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A,B", 1, 2)
      assert {:error, :round_not_closed} = QuizTournament.export_answers_csv(pid, 1)
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:ok, 2} = QuizTournament.start_round(pid, [2])
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:ok, 3} = QuizTournament.start_round(pid, [3])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A,B", 3, 4)
      assert :ok = QuizTournament.pause(pid)

      header = "round,team,question,choice,correct,points,category\n"
      first = "1,\"A,B\",1,2,true,10,Geral\n"
      second = "2,\"A,B\",2,,false,0,Geral\n"
      assert {:ok, header <> first} == QuizTournament.export_answers_csv(pid, 1)
      assert {:ok, header <> second} == QuizTournament.export_answers_csv(pid, 2)
      assert QuizTournament.export_answers_csv(pid) == header <> first <> second
      assert {:error, :round_not_closed} = QuizTournament.export_answers_csv(pid, 3)
      assert {:error, :round_not_closed} = QuizTournament.export_answers_csv(pid, 4)
      assert {:error, :invalid_round_number} = QuizTournament.export_answers_csv(pid, 0)
      assert {:error, :invalid_round_number} = QuizTournament.export_answers_csv(pid, "1")
      assert {:ok, %{number: 3, paused: true}} = QuizTournament.round_progress(pid)
    end

    test "exports each answer and omits hidden correct choice" do
      pid = room() |> register(["A"]) |> play([1])
      assert {:ok, :recorded} = QuizTournament.submit(pid, "A", 1, 2)
      assert {:ok, _} = QuizTournament.close_round(pid)
      lines = String.split(QuizTournament.export_answers_csv(pid), "\n", trim: true)
      assert length(lines) == 2
      assert Enum.at(lines, 1) == "1,A,1,2,true,10,Geral"
    end
  end

  describe "concurrent and independent rooms" do
    test "different rooms do not share state" do
      one = room() |> register(["A"]) |> play([1])
      two = room() |> register(["B"]) |> play([2])
      assert {:ok, :recorded} = QuizTournament.submit(one, "A", 1, 2)
      assert QuizTournament.status(two).submissions == 0
      assert {:ok, _} = QuizTournament.close_round(one)
      assert QuizTournament.status(two).completed_rounds == 0
    end

    test "concurrent submissions are serialized" do
      pid = room() |> register(["A"]) |> play([1])
      responses = 1..12 |> Task.async_stream(fn _ ->
        QuizTournament.submit(pid, "A", 1, 2)
      end, max_concurrency: 12) |> Enum.map(fn {:ok, value} -> value end)
      assert Enum.count(responses, &(&1 == {:ok, :recorded})) == 1
      assert Enum.count(responses, &(&1 == {:error, :already_answered})) == 11
      assert QuizTournament.status(pid).submissions == 1
    end

    test "round close is safe against repeated calls" do
      pid = room() |> register(["A"]) |> play([1])
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert {:error, :no_active_round} = QuizTournament.close_round(pid)
      assert QuizTournament.status(pid).completed_rounds == 1
    end

    test "large valid room remains within configured bounds" do
      pid = room(Map.new(1..50, &{&1, rem(&1, 4) + 1}), max_teams: 20)
      Enum.each(1..20, fn n ->
        assert {:ok, _} = QuizTournament.register(pid, "Equipe #{n}")
      end)
      assert {:error, :team_limit} = QuizTournament.register(pid, "Extra")
      assert {:ok, 1} = QuizTournament.start_round(pid, Enum.to_list(1..50))
      assert {:ok, _} = QuizTournament.close_round(pid)
      assert QuizTournament.status(pid).completed_rounds == 1
      assert length(QuizTournament.leaderboard(pid)) == 20
    end
  end
  test "shows anonymous totals for the active round without choices or mutation" do
    pid = room() |> register(["Equipe fictícia A", "Equipe fictícia B"])
    assert {:error, :no_active_round} = QuizTournament.round_totals(pid)
    assert {:ok, 1} = QuizTournament.start_round(pid, [1, 2])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia A", 1, 2)
    assert :ok = QuizTournament.pause(pid)
    before = QuizTournament.history(pid)

    assert {:ok, %{number: 1, paused: true, question_count: 2, team_count: 2,
      submitted: 1, remaining: 3}} == QuizTournament.round_totals(pid)
    assert before == QuizTournament.history(pid)

    assert {:ok, _} = QuizTournament.close_round(pid)
    assert {:error, :no_active_round} = QuizTournament.round_totals(pid)
  end

  test "reports response counts in round order without exposing choices" do
    pid = room() |> register(["Equipe fictícia A", "Equipe fictícia B"])
    snapshot = fn -> apply(QuizTournament, :round_question_totals, [pid]) end
    assert snapshot.() == {:error, :no_active_round}
    assert {:ok, 1} = QuizTournament.start_round(pid, [3, 1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia A", 1, 2)
    assert :ok = QuizTournament.pause(pid)
    assert snapshot.() == {:ok, %{number: 1, paused: true, team_count: 2, questions: [
      %{id: 3, submitted: 0, remaining: 2},
      %{id: 1, submitted: 1, remaining: 1}
    ]}}
    assert QuizTournament.history(pid) == []
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert snapshot.() == {:error, :no_active_round}
  end

  test "lists unused question IDs by category without exposing answers" do
    pid = room(%{
      8 => %{correct: 4, points: 20, category: "História"},
      2 => %{correct: 3, category: "História"},
      5 => %{correct: 1, category: "Geografia"}
    }) |> register(["Equipe fictícia"])

    assert QuizTournament.remaining_question_ids(pid, " História ") == {:ok, [2, 8]}
    assert {:ok, 1} = QuizTournament.start_round(pid, [8])
    assert :ok = QuizTournament.pause(pid)
    assert QuizTournament.remaining_question_ids(pid, "História") == {:ok, [2]}
    assert QuizTournament.remaining_question_ids(pid, "Geografia") == {:ok, [5]}
    assert QuizTournament.remaining_question_ids(pid, "Não cadastrada") == {:ok, []}
    for invalid <- [nil, " ", String.duplicate("a", 200)] do
      assert QuizTournament.remaining_question_ids(pid, invalid) == {:error, :invalid_category}
    end
    assert QuizTournament.remaining_question_ids(pid) == [2, 5]
  end

  test "closed round totals omit identities, answers and points" do
    pid = room() |> register(["Equipe fictícia A", "Equipe fictícia B"])
    totals = fn number -> apply(QuizTournament, :closed_round_totals, [pid, number]) end
    assert {:error, :unknown_round} = totals.(1)
    assert {:error, :invalid_round} = totals.("1")
    assert {:ok, 1} = QuizTournament.start_round(pid, [1, 2])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia A", 1, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia B", 1, 3)
    assert {:error, :round_not_closed} = totals.(1)
    assert :ok = QuizTournament.pause(pid)
    assert {:error, :round_not_closed} = totals.(1)
    assert {:ok, _} = QuizTournament.close_round(pid)
    expected = %{number: 1, question_count: 2, team_count: 2,
      submitted: 2, correct: 1, wrong: 1, remaining: 2}
    assert {:ok, ^expected} = totals.(1)
    assert {:ok, 2} = QuizTournament.start_round(pid, [3])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia A", 3, 4)
    before = {QuizTournament.history(pid), QuizTournament.leaderboard(pid), QuizTournament.status(pid)}
    assert {:ok, ^expected} = totals.(1)
    assert {:error, :round_not_closed} = totals.(2)
    assert {:error, :unknown_round} = totals.(3)
    assert before == {QuizTournament.history(pid), QuizTournament.leaderboard(pid), QuizTournament.status(pid)}
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert totals.(2) == {:ok, %{number: 2, question_count: 1, team_count: 2,
      submitted: 1, correct: 1, wrong: 0, remaining: 1}}
    assert {:ok, 3} = QuizTournament.start_round(pid, [4])
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert totals.(3) == {:ok, %{number: 3, question_count: 1, team_count: 2,
      submitted: 0, correct: 0, wrong: 0, remaining: 2}}
  end

  test "closed question totals distinguish missed responses without exposing identities" do
    pid = room() |> register(["Equipe fictícia A", "Equipe fictícia B", "Equipe fictícia C"])
    totals = fn number -> apply(QuizTournament, :closed_round_question_totals, [pid, number]) end
    assert totals.(1) == {:error, :unknown_round}
    assert totals.("1") == {:error, :invalid_round}
    assert {:ok, 1} = QuizTournament.start_round(pid, [2, 1, 3])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia A", 1, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia B", 1, 3)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia C", 2, 1)
    assert :ok = QuizTournament.pause(pid)
    assert totals.(1) == {:error, :round_not_closed}
    assert {:ok, _} = QuizTournament.close_round(pid, 1)
    expected = {:ok, %{number: 1, team_count: 3, questions: [
      %{id: 2, submitted: 1, correct: 1, wrong: 0, remaining: 2},
      %{id: 1, submitted: 2, correct: 1, wrong: 1, remaining: 1},
      %{id: 3, submitted: 0, correct: 0, wrong: 0, remaining: 3}
    ]}}
    assert totals.(1) == expected
    assert {:ok, 2} = QuizTournament.start_round(pid, [4])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe fictícia A", 4, 3)
    before = :sys.get_state(pid)
    assert totals.(1) == expected
    assert totals.(2) == {:error, :round_not_closed}
    assert totals.(3) == {:error, :unknown_round}
    assert :sys.get_state(pid) == before
  end

  test "aggregate CSV exports only closed rounds and hides team choices" do
    pid = room() |> register(["Equipe privada A", "Equipe privada B"])
    export = fn -> apply(QuizTournament, :export_question_totals_csv, [pid]) end
    header = "round,question,submitted,correct,wrong,remaining\n"
    assert export.() == header
    assert {:ok, 1} = QuizTournament.start_round(pid, [2, 1])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe privada A", 1, 2)
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe privada B", 1, 3)
    assert export.() == header
    assert {:ok, _} = QuizTournament.close_round(pid)
    expected = header <> "1,2,0,0,0,2\n1,1,2,1,1,0\n"
    assert export.() == expected
    assert {:ok, 2} = QuizTournament.start_round(pid, [3])
    assert {:ok, :recorded} = QuizTournament.submit(pid, "Equipe privada A", 3, 4)
    assert :ok = QuizTournament.pause(pid)
    state = :sys.get_state(pid)
    assert export.() == expected
    assert :sys.get_state(pid) == state
    assert {:ok, _} = QuizTournament.close_round(pid)
    assert export.() == expected <> "2,3,1,1,0,1\n"
    refute String.contains?(export.(), ["Equipe", "choice", "points", "category"])
  end

end
