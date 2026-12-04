module ReadingListItemsHelper
  # /readinglist (posts) or /readinglist?tab=jobs / mock_tests
  def reading_list_tab_path(tab)
    tab == "posts" ? "/readinglist" : "/readinglist?tab=#{tab}"
  end
end
