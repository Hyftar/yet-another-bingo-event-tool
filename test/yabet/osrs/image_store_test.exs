defmodule Yabet.Osrs.ImageStoreTest do
  use Yabet.DataCase, async: true
  use Oban.Testing, repo: Yabet.Repo

  alias Yabet.Osrs
  alias Yabet.Osrs.ImageStore
  alias Yabet.Osrs.Wiki
  alias Yabet.Workers.RefreshItemImageWorker

  import Yabet.Fixtures

  # Answers for the wiki, and tells the test about every request.
  defp serve(body, status \\ 200) do
    test = self()

    Req.Test.stub(Wiki, fn conn ->
      send(test, {:asked, conn.request_path})
      Plug.Conn.send_resp(conn, status, body)
    end)
  end

  defp saved(file_name, days_ago) do
    Osrs.save_item_image!(%{
      file_name: file_name,
      data: png("old"),
      fetched_at: DateTime.add(DateTime.utc_now(), -days_ago, :day)
    })
  end

  test "asks the wiki once, however many items share the icon" do
    for _ <- 1..2, do: item(%{image: "Guam in a box?.png"})
    body = png()
    serve(body)

    assert ImageStore.fetch("Guam in a box?.png") == {:ok, body}
    assert_received {:asked, "/images/Guam_in_a_box%3F.png"}

    assert ImageStore.fetch("Guam in a box?.png") == {:ok, body}
    refute_received {:asked, _path}
    refute_enqueued(worker: RefreshItemImageWorker)
  end

  test "does not ask for a file no item has" do
    serve(png())

    assert ImageStore.fetch("Main page logo.png") == {:error, :unknown_image}
    refute_received {:asked, _path}
  end

  test "keeps nothing when the wiki fails or sends something else" do
    item(%{image: "Fang.png"})

    serve("", 404)
    assert ImageStore.download("Fang.png") == {:error, {:unexpected_status, 404}}

    serve("<html></html>")
    assert ImageStore.download("Fang.png") == {:error, :not_a_png}

    assert Osrs.get_item_image!("Fang.png").data == nil
  end

  test "leaves an icon that failed alone for a few minutes" do
    item(%{image: "Fang.png"})
    serve("", 503)
    assert {:error, {:unexpected_status, 503}} = ImageStore.fetch("Fang.png")
    assert_received {:asked, _path}

    serve(png())
    assert ImageStore.fetch("Fang.png") == {:error, :failed_recently}
    refute_received {:asked, _path}

    failed_at = DateTime.add(DateTime.utc_now(), -6, :minute)
    Osrs.save_item_image_failure!(%{file_name: "Fang.png", failed_at: failed_at})
    assert ImageStore.fetch("Fang.png") == {:ok, png()}
  end

  test "takes a name only as it is written" do
    saved("Fang.png", 31)

    for name <- [" Fang.png", "Fang.png\t", "", " ", "Fa\nng.png", "Fang\0.png", <<255>>] do
      assert ImageStore.fetch(name) == {:error, :unknown_image}
    end

    refute_enqueued(worker: RefreshItemImageWorker)
  end

  test "hands out an old copy right away, and has it replaced once" do
    saved("Fang.png", 31)
    serve(png("new"))

    for _ <- 1..2, do: assert(ImageStore.fetch("Fang.png") == {:ok, png("old")})
    refute_received {:asked, _path}

    assert [job] = all_enqueued(worker: RefreshItemImageWorker)
    assert perform_job(RefreshItemImageWorker, job.args) == :ok
    assert ImageStore.fetch("Fang.png") == {:ok, png("new")}
    assert length(all_enqueued(worker: RefreshItemImageWorker)) == 1
  end

  test "keeps the old copy when it cannot be replaced" do
    saved("Fang.png", 31)

    serve("", 503)
    args = %{file_name: "Fang.png"}
    assert {:error, {:unexpected_status, 503}} = perform_job(RefreshItemImageWorker, args)

    serve("", 404)
    assert {:cancel, :not_on_the_wiki} = perform_job(RefreshItemImageWorker, args)

    assert ImageStore.fetch("Fang.png") == {:ok, png("old")}
  end
end
