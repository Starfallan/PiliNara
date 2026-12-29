import 'package:PiliPlus/common/widgets/modal_bottom_sheet_layout.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/search/article_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/article/view.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/search_panel/controller.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchArticleController
    extends SearchPanelController<SearchArticleData, SearchArticleItemModel> {
  SearchArticleController({
    required super.keyword,
    required super.searchType,
    required super.tag,
  });

  @override
  void onInit() {
    super.onInit();
    articleZoneType = ArticleZoneType.all.obs;
    jump2Article();
  }

  void jump2Article() {
    String? cvid = RegExp(
      r'^cv(id)?(\d+)$',
      caseSensitive: false,
    ).matchAsPrefix(keyword)?.group(2);
    if (cvid != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ArticlePage.toArticlePage(id: cvid, type: .read),
      );
    }
  }

  Rx<ArticleOrderType> articleOrderType = ArticleOrderType.totalrank.obs;

  @override
  bool customHandleResponse(bool isRefresh, Success<SearchArticleData> response) {
    searchResultController?.count[searchType.index] =
        response.response.numResults ?? 0;
    final list = response.response.list;
    if (list != null) {
      list.removeWhere(
        (item) => RecommendFilter.searchShouldRemove(
          item.mid,
          item.title.map((e) => e.text).join(),
        ),
      );
    }
    return false;
  }

  void onShowFilterDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(),
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final theme = Theme.of(context);
          final child = SingleChildScrollView(
            child: ViewSafeArea.bottom(
              minTop: 20,
              minLeft: 16,
              minRight: 16,
              minBottom: 100,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                const Text('排序', style: TextStyle(fontSize: 16)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ArticleOrderType.values.map(
                    (e) {
                      final isCurr = e == articleOrderType.value;
                      return SearchText(
                        text: e.label,
                        onTap: (_) {
                          articleOrderType.value = e;
                          order = e.order;
                          onSortSearch(label: e.label);
                        },
                        bgColor: isCurr
                            ? theme.colorScheme.secondaryContainer
                            : null,
                        textColor: isCurr
                            ? theme.colorScheme.onSecondaryContainer
                            : null,
                      );
                    },
                  ).toList(),
                ),
                const SizedBox(height: 20),
                const Text('分区', style: TextStyle(fontSize: 16)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ArticleZoneType.values.map(
                    (e) {
                      final isCurr = e == articleZoneType!.value;
                      return SearchText(
                        text: e.label,
                        onTap: (_) {
                          articleZoneType!.value = e;
                          onSortSearch(label: e.label);
                        },
                        bgColor: isCurr
                            ? theme.colorScheme.secondaryContainer
                            : null,
                        textColor: isCurr
                            ? theme.colorScheme.onSecondaryContainer
                            : null,
                      );
                    },
                  ).toList(),
                ),
                buildKeywordFilterSection(context, theme, setState),
              ],
            ),
          ),
        );
        return ModalBottomSheetLayout.width(child: child);
      }),
    );
  }
}
