Code.require_file("../tournament.exs", __DIR__)

for size <- [10, 25, 50] do
  measurements =
    for _ <- 1..4 do
      bank = Map.new(1..size, &{&1, 1})
      {:ok, pid} = QuizTournament.start_link(bank, max_teams: size)
      names = Enum.map(1..size, &"Equipe fictícia #{&1}")
      Enum.each(names, fn name -> {:ok, ^name} = QuizTournament.register(pid, name) end)
      {:ok, 1} = QuizTournament.start_round(pid, Enum.to_list(1..size))
      {submit_us, _} = :timer.tc(fn ->
        for name <- names, id <- 1..size do
          {:ok, :recorded} = QuizTournament.submit(pid, name, id, 1)
        end
      end)
      {close_us, {:ok, report}} = :timer.tc(fn -> QuizTournament.close_round(pid) end)
      true = report.submissions == size * size
      {csv_us, csv} = :timer.tc(fn -> QuizTournament.export_answers_csv(pid) end)
      true = length(String.split(csv, "\n", trim: true)) == size * size + 1
      GenServer.stop(pid)
      {submit_us, close_us, csv_us}
    end
  values = Enum.drop(measurements, 1)
  medians = for index <- 0..2, do: values |> Enum.map(&elem(&1, index)) |> Enum.sort() |> Enum.at(1)
  IO.puts("#{size * size} respostas: #{Enum.join(medians, "/")} microssegundos (registro/apuração/CSV)")
end
