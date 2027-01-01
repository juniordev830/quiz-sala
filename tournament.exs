defmodule QuizTournament do
  @moduledoc """
  Tournament coordinator for classroom quizzes.

  Teams register before play. A round exposes a selected subset of the question
  bank, and each team can submit one answer to each question. Answers are kept
  private until the round closes. The scoreboard is deterministic and ties are
  resolved by correct answers, then by the normalized team name.
  """
  use GenServer

  @max_events 1024
  @max_questions 500
  @max_team_name 80
  @max_category_name 60
  @max_team_bytes 320
  @max_category_bytes 240

  def start_link(questions, opts \\ []) do
    with {:ok, bank} <- normalize_bank(questions),
         {:ok, max_teams} <- validate_max_teams(opts) do
      GenServer.start_link(__MODULE__, {bank, max_teams})
    end
  end

  def register(pid, name), do: GenServer.call(pid, {:register, name})
  def unregister(pid, name), do: GenServer.call(pid, {:unregister, name})
  def add_question(pid, id, question), do: GenServer.call(pid, {:add_question, id, question})
  def start_round(pid, ids), do: GenServer.call(pid, {:start_round, ids})
  def submit(pid, name, id, choice), do: GenServer.call(pid, {:submit, name, id, choice})
  def pause(pid), do: GenServer.call(pid, :pause)
  def resume(pid), do: GenServer.call(pid, :resume)
  @doc "Pauses only the open round matching the organizer's expected number."
  def pause(pid, expected_round), do: GenServer.call(pid, {:pause, expected_round})

  @doc "Resumes only the open round matching the organizer's expected number."
  def resume(pid, expected_round), do: GenServer.call(pid, {:resume, expected_round})

  def close_round(pid), do: GenServer.call(pid, :close_round)

  @doc "Closes a round only if its number still matches the caller's observation."
  def close_round(pid, expected_round), do: GenServer.call(pid, {:close_round, expected_round})
  @doc "Closes the expected round only after every team answers every selected question."
  def close_complete_round(pid, expected_round),
    do: GenServer.call(pid, {:close_complete_round, expected_round})

  def leaderboard(pid), do: GenServer.call(pid, :leaderboard)
  def status(pid), do: GenServer.call(pid, :status)

  @doc "Returns round submission counts, without exposing any answers or scores."
  def round_progress(pid), do: GenServer.call(pid, :round_progress)

  @doc "Returns only aggregate submission counts for the open round."
  def round_totals(pid), do: GenServer.call(pid, :round_totals)

  @doc "Returns submitted and remaining answer counts per active question, without team names or choices."
  def round_question_totals(pid), do: GenServer.call(pid, :round_question_totals)

  @doc "Returns aggregate counts of closed rounds, excluding the active round."
  def tournament_totals(pid), do: GenServer.call(pid, :tournament_totals)

  def history(pid), do: GenServer.call(pid, :history)
  @doc "Returns one completed round without exposing answers from the current round."
  def round_report(pid, number), do: GenServer.call(pid, {:round_report, number})

  @doc "Returns aggregate counts for one closed round, without identities, choices or points."
  def closed_round_totals(pid, number), do: GenServer.call(pid, {:closed_round_totals, number})

  @doc "Returns response and correctness counts per question of one closed round."
  def closed_round_question_totals(pid, number),
    do: GenServer.call(pid, {:closed_round_question_totals, number})

  def category_stats(pid), do: GenServer.call(pid, :category_stats)
  def team_report(pid, name), do: GenServer.call(pid, {:team_report, name})
  @doc "Exports per-question totals for all closed rounds, without team names, choices or points."
  def export_question_totals_csv(pid), do: GenServer.call(pid, :export_question_totals_csv)

  def export_csv(pid), do: GenServer.call(pid, :export_csv)
  def export_answers_csv(pid), do: GenServer.call(pid, :export_answers_csv)

  @doc "Exports the answer report for a single closed round."
  def export_answers_csv(pid, round_number),
    do: GenServer.call(pid, {:export_answers_csv, round_number})
  @doc "Count question bank coverage by category without returning question IDs."
  def question_bank_coverage(pid), do: GenServer.call(pid, :question_bank_coverage)

  def question_ids(pid), do: GenServer.call(pid, :question_ids)

  @doc "Lists, in ascending order, IDs not selected for any current or past round."
  def remaining_question_ids(pid), do: GenServer.call(pid, :remaining_question_ids)

  @doc "Returns sorted unused question IDs for one exact category."
  def remaining_question_ids(pid, category),
    do: GenServer.call(pid, {:remaining_question_ids, category})

  @impl true
  def init({bank, max_teams}) do
    {:ok,
     %{
       bank: bank,
       max_teams: max_teams,
       teams: %{},
       used_questions: MapSet.new(),
       current: nil,
       rounds: [],
       events: :queue.new(),
       event_sequence: 0,
       next_round: 1
     }}
  end

  def normalize_bank(questions) when is_map(questions) do
    cond do
      map_size(questions) == 0 -> {:error, :empty_bank}
      map_size(questions) > @max_questions -> {:error, :too_many_questions}
      true ->
        Enum.reduce_while(questions, {:ok, %{}}, fn {id, value}, {:ok, acc} ->
          case normalize_question(id, value) do
            {:ok, question} -> {:cont, {:ok, Map.put(acc, id, question)}}
            error -> {:halt, error}
          end
        end)
    end
  end

  def normalize_bank(_), do: {:error, :invalid_bank}

  def normalize_question(id, answer) when not is_map(answer) do
    normalize_question(id, %{correct: answer, points: 10, category: "Geral"})
  end

  def normalize_question(id, question) when is_map(question) do
    correct = Map.get(question, :correct)
    points = Map.get(question, :points, 10)
    category = Map.get(question, :category, "Geral")

    cond do
      not is_integer(id) or id < 1 -> {:error, :invalid_question_id}
      not is_integer(correct) or correct not in 1..4 -> {:error, :invalid_correct_choice}
      not is_integer(points) or points not in 1..100 -> {:error, :invalid_points}
      not valid_category?(category) -> {:error, :invalid_category}
      true ->
        {:ok, %{correct: correct, points: points, category: :binary.copy(String.trim(category))}}
    end
  end

  def normalize_question(_, _), do: {:error, :invalid_question}

  defp valid_category?(category) do
    if is_binary(category) and String.valid?(category) do
      normalized = String.trim(category)
      normalized != "" and byte_size(normalized) <= @max_category_bytes and
        String.length(normalized) <= @max_category_name and
        not Regex.match?(~r/[\p{Cc}\p{Zl}\p{Zp}]/u, normalized)
    else
      false
    end
  end

  defp validate_max_teams(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      value = Keyword.get(opts, :max_teams, 100)
      if is_integer(value) and value in 1..500 do
        {:ok, value}
      else
        {:error, :invalid_team_limit}
      end
    else
      {:error, :invalid_options}
    end
  end

  defp validate_max_teams(_), do: {:error, :invalid_options}

  defp normalize_team(name) when is_binary(name) do
    if not String.valid?(name), do: {:error, :invalid_team}, else: normalize_valid_team(name)
  end

  defp normalize_team(_), do: {:error, :invalid_team}

  defp normalize_valid_team(name) do
    normalized = String.trim(name)

    cond do
      normalized == "" -> {:error, :invalid_team}
      byte_size(normalized) > @max_team_bytes -> {:error, :invalid_team}
      String.length(normalized) > @max_team_name -> {:error, :invalid_team}
      Regex.match?(~r/[\p{Cc}\p{Zl}\p{Zp}]/u, normalized) -> {:error, :invalid_team}
      true -> {:ok, :binary.copy(normalized)}
    end
  end

  # Diagnostic metadata is not an audit log: retain only a bounded window,
  # with no team names, question IDs or submitted choices.
  defp event(state, kind) do
    sequence = state.event_sequence + 1
    entry = %{sequence: sequence, kind: kind}
    events = :queue.in(entry, state.events)
    events = if sequence > @max_events, do: :queue.drop(events), else: events
    %{state | events: events, event_sequence: sequence}
  end

  defp new_team(name) do
    %{name: name, points: 0, correct: 0, wrong: 0, answered: 0, streak: 0,
      best_streak: 0, rounds: 0, by_category: %{}}
  end

  defp integer_id_list?([]), do: true
  defp integer_id_list?([id | rest]) when is_integer(id), do: integer_id_list?(rest)
  defp integer_id_list?(_), do: false

  @impl true
  def handle_call({:register, raw}, _from, state) do
    with {:ok, name} <- normalize_team(raw) do
      cond do
        (state.current != nil or state.next_round != 1) -> {:reply, {:error, :registration_closed}, state}
        Map.has_key?(state.teams, name) -> {:reply, {:error, :already_registered}, state}
        map_size(state.teams) >= state.max_teams -> {:reply, {:error, :team_limit}, state}
        true ->
          updated = %{state | teams: Map.put(state.teams, name, new_team(name))}
          {:reply, {:ok, name}, event(updated, :team_registered)}
      end
    else
      error -> {:reply, error, state}
    end
  end

  def handle_call({:unregister, raw}, _from, state) do
    with {:ok, name} <- normalize_team(raw) do
      cond do
        (state.current != nil or state.next_round != 1) -> {:reply, {:error, :registration_closed}, state}
        not Map.has_key?(state.teams, name) -> {:reply, {:error, :unknown_team}, state}
        true ->
          updated = %{state | teams: Map.delete(state.teams, name)}
          {:reply, :ok, event(updated, :team_removed)}
      end
    else
      error -> {:reply, error, state}
    end
  end

  def handle_call({:add_question, id, question}, _from, state) do
    cond do
      (state.current != nil or state.next_round != 1) -> {:reply, {:error, :bank_locked}, state}
      Map.has_key?(state.bank, id) -> {:reply, {:error, :duplicate_question}, state}
      map_size(state.bank) >= @max_questions -> {:reply, {:error, :too_many_questions}, state}
      true ->
        case normalize_question(id, question) do
          {:ok, normalized} ->
            updated = %{state | bank: Map.put(state.bank, id, normalized)}
            {:reply, :ok, event(updated, :question_added)}
          error -> {:reply, error, state}
        end
    end
  end

  def handle_call({:start_round, ids}, _from, state) do
    cond do
      state.current != nil -> {:reply, {:error, :round_already_open}, state}
      map_size(state.teams) == 0 -> {:reply, {:error, :no_teams}, state}
      ids == [] or not integer_id_list?(ids) -> {:reply, {:error, :invalid_round}, state}
      length(ids) != length(Enum.uniq(ids)) -> {:reply, {:error, :duplicate_round_question}, state}
      Enum.any?(ids, &(not Map.has_key?(state.bank, &1))) ->
        {:reply, {:error, :unknown_question}, state}
      Enum.any?(ids, &MapSet.member?(state.used_questions, &1)) ->
        {:reply, {:error, :question_already_used}, state}
      true ->
        round = %{number: state.next_round, ids: ids, answers: %{}, paused: false}
        updated = %{state | current: round,
          used_questions: Enum.reduce(ids, state.used_questions, &MapSet.put(&2, &1))}
        {:reply, {:ok, round.number}, event(updated, :round_started)}
    end
  end

  def handle_call({:submit, raw, id, choice}, _from, state) do
    with {:ok, name} <- normalize_team(raw) do
      cond do
        state.current == nil -> {:reply, {:error, :no_active_round}, state}
        state.current.paused -> {:reply, {:error, :round_paused}, state}
        not Map.has_key?(state.teams, name) -> {:reply, {:error, :unknown_team}, state}
        not is_integer(id) or id not in state.current.ids ->
          {:reply, {:error, :question_not_in_round}, state}
        not is_integer(choice) or choice not in 1..4 ->
          {:reply, {:error, :invalid_choice}, state}
        Map.has_key?(state.current.answers, {name, id}) ->
          {:reply, {:error, :already_answered}, state}
        true ->
          current = %{state.current | answers:
            Map.put(state.current.answers, {name, id}, choice)}
          updated = %{state | current: current}
          {:reply, {:ok, :recorded}, event(updated, :answer_recorded)}
      end
    else
      error -> {:reply, error, state}
    end
  end

  def handle_call(:pause, _from, state) do
    cond do
      state.current == nil -> {:reply, {:error, :no_active_round}, state}
      state.current.paused -> {:reply, {:error, :already_paused}, state}
      true ->
        updated = %{state | current: %{state.current | paused: true}}
        {:reply, :ok, event(updated, :round_paused)}
    end
  end

  def handle_call(:resume, _from, state) do
    cond do
      state.current == nil -> {:reply, {:error, :no_active_round}, state}
      not state.current.paused -> {:reply, {:error, :not_paused}, state}
      true ->
        updated = %{state | current: %{state.current | paused: false}}
        {:reply, :ok, event(updated, :round_resumed)}
    end
  end

  def handle_call({action, expected_round}, from, state)
      when action in [:pause, :resume, :close_round, :close_complete_round] do
    cond do
      not is_integer(expected_round) or expected_round < 1 ->
        {:reply, {:error, :invalid_round_number}, state}

      state.current == nil ->
        {:reply, {:error, :no_active_round}, state}

      state.current.number != expected_round ->
        {:reply, {:error, :round_mismatch}, state}

      action == :close_complete_round ->
        # The answer map contains only one valid submission per registered
        # team/question pair. Compare counts in the same serialized callback
        # that closes the round, never from a separate progress query.
        expected_answers = map_size(state.teams) * length(state.current.ids)
        if map_size(state.current.answers) == expected_answers do
          handle_call(:close_round, from, state)
        else
          {:reply, {:error, :round_incomplete}, state}
        end

      true ->
        handle_call(action, from, state)
    end
  end

  def handle_call(:close_round, _from, state) do
    if state.current == nil do
      {:reply, {:error, :no_active_round}, state}
    else
      round = state.current
      {teams, details} = score_round(state.teams, state.bank, round)
      summary = %{number: round.number, questions: round.ids,
        details: details, submissions: map_size(round.answers)}
      updated = %{state | teams: teams, current: nil,
        rounds: [summary | state.rounds], next_round: state.next_round + 1}
      {:reply, {:ok, summary}, event(updated, :round_closed)}
    end
  end


  def handle_call(:leaderboard, _from, state) do
    sorted = state.teams |> Map.values()
      |> Enum.sort_by(fn team -> {-team.points, -team.correct, team.name} end)
    {_, ranked} = Enum.reduce(sorted, {0, []}, fn team, {position, rows} ->
      rank = position + 1
      {rank, [%{rank: rank, name: team.name, points: team.points,
        correct: team.correct, answered: team.answered,
        best_streak: team.best_streak} | rows]}
    end)
    {:reply, Enum.reverse(ranked), state}
  end

  def handle_call(:status, _from, state) do
    status = %{teams: map_size(state.teams), questions: map_size(state.bank),
      used_questions: MapSet.size(state.used_questions),
      completed_rounds: length(state.rounds),
      active_round: if(state.current, do: state.current.number, else: nil),
      paused: if(state.current, do: state.current.paused, else: false),
      submissions: if(state.current, do: map_size(state.current.answers), else: 0)}
    {:reply, status, state}
  end

  def handle_call(:round_progress, _from, %{current: nil} = state) do
    {:reply, {:error, :no_active_round}, state}
  end

  def handle_call(:round_progress, _from, state) do
    round = state.current
    question_count = length(round.ids)

    submitted_by_team =
      Enum.reduce(round.answers, %{}, fn {{name, _id}, _choice}, counts ->
        Map.update(counts, name, 1, &(&1 + 1))
      end)

    teams =
      state.teams
      |> Map.keys()
      |> Enum.sort()
      |> Enum.map(fn name ->
        submitted = Map.get(submitted_by_team, name, 0)
        %{name: name, submitted: submitted, remaining: question_count - submitted}
      end)

    progress = %{number: round.number, paused: round.paused, question_count: question_count, teams: teams}
    {:reply, {:ok, progress}, state}
  end

  def handle_call(:round_totals, _from, %{current: nil} = state) do
    {:reply, {:error, :no_active_round}, state}
  end

  def handle_call(:round_totals, _from, state) do
    round = state.current
    question_count = length(round.ids)
    team_count = map_size(state.teams)
    submitted = map_size(round.answers)

    totals = %{number: round.number, paused: round.paused, question_count: question_count,
      team_count: team_count, submitted: submitted, remaining: question_count * team_count - submitted}
    {:reply, {:ok, totals}, state}
  end

  def handle_call(:round_question_totals, _from, %{current: nil} = state) do
    {:reply, {:error, :no_active_round}, state}
  end

  def handle_call(:round_question_totals, _from, state) do
    round = state.current
    team_count = map_size(state.teams)
    by_question = Enum.reduce(round.answers, %{}, fn {{_name, id}, _choice}, counts ->
      Map.update(counts, id, 1, &(&1 + 1))
    end)

    questions = Enum.map(round.ids, fn id ->
      submitted = Map.get(by_question, id, 0)
      %{id: id, submitted: submitted, remaining: team_count - submitted}
    end)

    totals = %{number: round.number, paused: round.paused, team_count: team_count, questions: questions}
    {:reply, {:ok, totals}, state}
  end

  def handle_call(:tournament_totals, _from, state) do
    team_count = map_size(state.teams)
    counts = Enum.reduce(state.rounds, %{rounds: 0, questions: 0, submitted: 0, correct: 0},
      fn round, acc ->
        %{rounds: acc.rounds + 1, questions: acc.questions + length(round.questions),
          submitted: acc.submitted + round.submissions,
          correct: acc.correct + Enum.count(round.details, & &1.correct)}
      end)
    possible = counts.questions * team_count
    totals = Map.merge(counts, %{possible: possible,
      wrong: counts.submitted - counts.correct, remaining: possible - counts.submitted})
    {:reply, totals, state}
  end

  def handle_call(:history, _from, state) do
    {:reply, Enum.reverse(state.rounds), state}
  end

  def handle_call({:round_report, number}, _from, state) do
    {:reply, find_closed_round(state, number), state}
  end

  def handle_call({:closed_round_totals, number}, _from, state) do
    result =
      with {:ok, round} <- find_closed_round(state, number) do
        correct = Enum.count(round.details, & &1.correct)
        question_count = length(round.questions)
        team_count = map_size(state.teams)
        {:ok, %{number: round.number, question_count: question_count,
          team_count: team_count, submitted: round.submissions, correct: correct,
          wrong: round.submissions - correct,
          remaining: question_count * team_count - round.submissions}}
      end
    {:reply, result, state}
  end

  def handle_call({:closed_round_question_totals, number}, _from, state) do
    result =
      with {:ok, round} <- find_closed_round(state, number) do
        team_count = map_size(state.teams)
        questions = closed_question_totals(round, team_count)

        {:ok, %{number: round.number, team_count: team_count, questions: questions}}
      end
    {:reply, result, state}
  end

  def handle_call(:question_bank_coverage, _from, state) do
    active_ids = if state.current, do: MapSet.new(state.current.ids), else: MapSet.new()

    coverage =
      Enum.reduce(state.bank, %{}, fn {id, question}, groups ->
        status = cond do
          MapSet.member?(active_ids, id) -> :active
          MapSet.member?(state.used_questions, id) -> :closed
          true -> :available
        end

        empty = %{category: question.category, total: 0, available: 0, active: 0, closed: 0}
        row = Map.get(groups, question.category, empty)
        updated = row |> Map.update!(:total, &(&1 + 1)) |> Map.update!(status, &(&1 + 1))
        Map.put(groups, question.category, updated)
      end)
      |> Map.values()
      |> Enum.sort_by(& &1.category)

    {:reply, coverage, state}
  end

  def handle_call(:question_ids, _from, state) do
    {:reply, state.bank |> Map.keys() |> Enum.sort(), state}
  end

  def handle_call(:remaining_question_ids, _from, state) do
    {:reply, unused_question_ids(state, nil), state}
  end

  def handle_call({:remaining_question_ids, category}, _from, state) do
    if valid_category?(category) do
      {:reply, {:ok, unused_question_ids(state, String.trim(category))}, state}
    else
      {:reply, {:error, :invalid_category}, state}
    end
  end

  def handle_call({:team_report, raw}, _from, state) do
    with {:ok, name} <- normalize_team(raw) do
      case Map.fetch(state.teams, name) do
        {:ok, team} -> {:reply, {:ok, team}, state}
        :error -> {:reply, {:error, :unknown_team}, state}
      end
    else
      error -> {:reply, error, state}
    end
  end

  def handle_call(:category_stats, _from, state) do
    result = Enum.reduce(state.teams, %{}, fn {_name, team}, categories ->
      Enum.reduce(team.by_category, categories, fn {category, row}, acc ->
        previous = Map.get(acc, category, %{answered: 0, correct: 0, points: 0})
        Map.put(acc, category, %{answered: previous.answered + row.answered,
          correct: previous.correct + row.correct,
          points: previous.points + row.points})
      end)
    end)
    {:reply, result, state}
  end

  def handle_call(:export_csv, _from, state) do
    sorted = state.teams |> Map.values()
      |> Enum.sort_by(fn team -> {-team.points, -team.correct, team.name} end)
    rows = Enum.map(sorted, fn team ->
      [team.name, team.points, team.correct, team.wrong,
       team.answered, team.best_streak, team.rounds]
    end)
    {:reply, csv(["team", "points", "correct", "wrong", "answered",
      "best_streak", "rounds"], rows), state}
  end

  def handle_call(:export_question_totals_csv, _from, state) do
    team_count = map_size(state.teams)
    rows =
      state.rounds
      |> Enum.reverse()
      |> Enum.flat_map(fn round ->
        Enum.map(closed_question_totals(round, team_count), fn question ->
          [round.number, question.id, question.submitted, question.correct,
           question.wrong, question.remaining]
        end)
      end)

    {:reply, csv(["round", "question", "submitted", "correct", "wrong", "remaining"], rows), state}
  end

  def handle_call(:export_answers_csv, _from, state) do
    {:reply, answers_csv(Enum.reverse(state.rounds)), state}
  end

  def handle_call({:export_answers_csv, number}, _from, state)
      when not is_integer(number) or number < 1 do
    {:reply, {:error, :invalid_round_number}, state}
  end

  def handle_call({:export_answers_csv, number}, _from, state) do
    case Enum.find(state.rounds, &(&1.number == number)) do
      nil -> {:reply, {:error, :round_not_closed}, state}
      round -> {:reply, {:ok, answers_csv([round])}, state}
    end
  end

  defp closed_question_totals(round, team_count) do
    by_question =
      Enum.reduce(round.details, %{}, fn row, counts ->
        if is_nil(row.choice) do
          counts
        else
          correct = if row.correct, do: 1, else: 0
          Map.update(counts, row.question, {1, correct}, fn {submitted, previous_correct} ->
            {submitted + 1, previous_correct + correct}
          end)
        end
      end)

    Enum.map(round.questions, fn id ->
      {submitted, correct} = Map.get(by_question, id, {0, 0})
      %{id: id, submitted: submitted, correct: correct, wrong: submitted - correct,
        remaining: team_count - submitted}
    end)
  end

  defp find_closed_round(state, number) do
    cond do
      not is_integer(number) or number < 1 -> {:error, :invalid_round}
      state.current != nil and state.current.number == number -> {:error, :round_not_closed}
      round = Enum.find(state.rounds, &(&1.number == number)) -> {:ok, round}
      true -> {:error, :unknown_round}
    end
  end

  defp unused_question_ids(state, category) do
    state.bank
    |> Enum.flat_map(fn {id, question} ->
      if (is_nil(category) or question.category == category) and
          not MapSet.member?(state.used_questions, id), do: [id], else: []
    end)
    |> Enum.sort()
  end

  defp answers_csv(rounds) do
    rows = Enum.flat_map(rounds, fn round ->
      Enum.map(round.details, fn row ->
        [round.number, row.team, row.question, row.choice,
         row.correct, row.points, row.category]
      end)
    end)
    csv(["round", "team", "question", "choice", "correct", "points", "category"], rows)
  end

  defp csv(header, rows) do
    ([header | rows]
     |> Enum.map(fn fields -> Enum.map_join(fields, ",", &escape_csv/1) end)
     |> Enum.join("\n")) <> "\n"
  end

  defp escape_csv(nil), do: ""
  defp escape_csv(value) do
    text = to_string(value)
    # Mitigate formula interpretation after whitespace/BOM and fullwidth markers.
    safe = if Regex.match?(~r/\A[\s\x{FEFF}]*[=+@\-＝＋＠－]/u, text),
      do: "'" <> text, else: text
    if String.contains?(safe, [",", "\"", "\r", "\n"]) do
      "\"" <> String.replace(safe, "\"", "\"\"") <> "\""
    else
      safe
    end
  end
  defp score_round(teams, bank, round) do
    names = Enum.sort(Map.keys(teams))
    {scored, reversed_details} = Enum.reduce(names, {teams, []}, fn name, {acc, details} ->
      original = Map.fetch!(acc, name)
      # Prepend to the shared accumulator and restore the full order just once.
      {team, rows} = Enum.reduce(round.ids, {original, details}, fn id, {team, rows} ->
        question = Map.fetch!(bank, id)

        case Map.fetch(round.answers, {name, id}) do
          :error ->
            {team, [%{team: name, question: id, choice: nil, correct: false,
              points: 0, category: question.category} | rows]}
          {:ok, choice} ->
            correct = choice == question.correct
            streak = if correct, do: team.streak + 1, else: 0
            bonus = if correct, do: min(streak - 1, 3) * 2, else: 0
            earned = if correct, do: question.points + bonus, else: 0
            category = Map.get(team.by_category, question.category,
              %{answered: 0, correct: 0, points: 0})
            category = %{answered: category.answered + 1,
              correct: category.correct + if(correct, do: 1, else: 0),
              points: category.points + earned}
            team = %{team | points: team.points + earned,
              correct: team.correct + if(correct, do: 1, else: 0),
              wrong: team.wrong + if(correct, do: 0, else: 1),
              answered: team.answered + 1, streak: streak,
              best_streak: max(team.best_streak, streak),
              by_category: Map.put(team.by_category, question.category, category)}
            row = %{team: name, question: id, choice: choice,
              correct: correct, points: earned, category: question.category}
            {team, [row | rows]}
        end
      end)
      team = %{team | rounds: team.rounds + 1}
      {Map.put(acc, name, team), rows}
    end)

    {scored, Enum.reverse(reversed_details)}
  end


end
