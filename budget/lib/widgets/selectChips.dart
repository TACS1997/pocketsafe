import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/linearGradientFadedEdges.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'dart:async';
import 'package:budget/colors.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'package:budget/pages/addButton.dart';
import 'util/widgetSize.dart';

class SelectChips<T> extends StatefulWidget {
  const SelectChips({
    super.key,
    required this.items,
    required this.getSelected,
    required this.onSelected,
    required this.getLabel,
    this.getCustomBorderColor,
    this.getCustomSelectedColor,
    this.extraWidgetBefore,
    this.extraWidgetAfter,
    this.onLongPress,
    this.wrapped = false,
    this.extraHorizontalPadding,
    this.getAvatar,
    this.selectedColor,
    this.scrollablePositionedList = true,
    this.padding,
    // If allowMultipleSelected, we use check marks
    this.allowMultipleSelected = true,
    this.extraWidgetBeforeSticky = false,
    this.backgroundColor,
    this.compactTitle,
    this.compactEmptyLabel,
  });
  final List<T> items;
  final bool Function(T) getSelected;
  final Function(T) onSelected;
  final String Function(T) getLabel;
  final Color? Function(T)? getCustomBorderColor;
  final Color? Function(T)? getCustomSelectedColor;
  final Widget? extraWidgetBefore;
  final Widget? extraWidgetAfter;
  final Function(T)? onLongPress;
  final bool wrapped;
  final double? extraHorizontalPadding;
  final Widget Function(T)? getAvatar;
  final Color? selectedColor;
  final scrollablePositionedList;
  final EdgeInsetsDirectional? padding;
  final bool allowMultipleSelected;
  final bool extraWidgetBeforeSticky;
  final Color? backgroundColor;
  // PocketSafe: with a title, one row "Title  current ▾" that opens all the options in a popup
  final String? compactTitle;
  final String? compactEmptyLabel; // PocketSafe: shown when nothing is picked (filters: "All")

  @override
  State<SelectChips<T>> createState() => _SelectChipsState<T>();
}

class _SelectChipsState<T> extends State<SelectChips<T>> {
  double heightOfScroll = 0;
  final ItemScrollController itemScrollController = ItemScrollController();
  final ScrollOffsetController scrollOffsetController =
      ScrollOffsetController();
  bool isDoneAnimation = false;

  @override
  void initState() {
    if (widget.wrapped == false) {
      Future.delayed(Duration(milliseconds: 0), () {
        int? scrollToIndex = null;
        int currentIndex = 0;
        for (T item in widget.items) {
          if (widget.getSelected(item)) {
            scrollToIndex = currentIndex;
            break;
          }
          currentIndex++;
        }
        // Extra widget at beginning
        if (widget.extraWidgetBefore != null &&
            scrollToIndex != null &&
            scrollToIndex > 0) {
          scrollToIndex = scrollToIndex + 1;
        }
        if (scrollToIndex != null && scrollToIndex != 0) {
          itemScrollController.scrollTo(
            index: scrollToIndex,
            duration: Duration(milliseconds: 500),
            curve: Curves.easeInOutCubicEmphasized,
            alignment: widget.extraWidgetBeforeSticky &&
                    widget.extraWidgetBefore != null
                ? 0.4
                : 0.06,
          );
        }
      });
      Future.delayed(Duration(milliseconds: 1000), () {
        if (mounted)
          setState(() {
            isDoneAnimation = true;
          });
      });
    }
    super.initState();
  }

  /// The option's own colour (accounts, budgets, goals have one), else the app's accent.
  Color optionColor(T item) {
    try {
      final String? c = (item as dynamic).colour;
      if (c != null) return HexColor(c);
    } catch (_) {}
    return widget.getCustomBorderColor?.call(item) ?? Theme.of(context).colorScheme.primary;
  }

  /// One line per option: a circle in its colour (filled with a tick when chosen), then its name.
  /// Single choice closes on tap; several stay open to tick more.
  Future openCompact() async {
    await openBottomSheet(
      context,
      PopupFramework(
        title: widget.compactTitle,
        child: StatefulBuilder(
          builder: (c, setPopup) => Column(children: [
            for (final T item in widget.items)
              Tappable(
                borderRadius: 15,
                color: Colors.transparent,
                onTap: () {
                  widget.onSelected(item);
                  setPopup(() {});
                  if (!widget.allowMultipleSelected) Navigator.pop(c);
                },
                onLongPress: widget.onLongPress == null ? null : () => widget.onLongPress!(item),
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 8, vertical: 11),
                  child: Row(children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        shape: widget.allowMultipleSelected ? BoxShape.rectangle : BoxShape.circle,
                        borderRadius: widget.allowMultipleSelected ? BorderRadius.circular(8) : null,
                        color: widget.getSelected(item) ? optionColor(item) : Colors.transparent,
                        border: Border.all(color: optionColor(item), width: 2.5),
                      ),
                      child: widget.getSelected(item)
                          ? Icon(Icons.check_rounded, size: 18,
                              color: optionColor(item).computeLuminance() > 0.5 ? Colors.black : Colors.white)
                          : null,
                    ),
                    SizedBox(width: 16),
                    Expanded(child: TextFont(text: widget.getLabel(item), fontSize: 18, marquee: true)),
                  ]),
                ),
              ),
            if (widget.extraWidgetAfter != null) widget.extraWidgetAfter!,
          ]),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget compactRow(BuildContext context) {
    final String chosen = widget.items.where(widget.getSelected).map(widget.getLabel).join(", ");
    return Padding(
      padding: widget.padding ?? EdgeInsetsDirectional.symmetric(horizontal: 18 + (widget.extraHorizontalPadding ?? 0), vertical: 3),
      child: Tappable(
        color: getColor(context, "lightDarkAccent"),
        borderRadius: 15,
        onTap: openCompact,
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 13),
          child: Row(children: [
            TextFont(text: widget.compactTitle!, fontSize: 16, fontWeight: FontWeight.bold),
            SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextFont(text: chosen == "" ? (widget.compactEmptyLabel ?? "-") : chosen, fontSize: 16, marquee: true),
              ),
            ),
            Icon(Icons.expand_more_rounded),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compactTitle != null && !widget.wrapped) return compactRow(context);
    List<Widget> children = [
      if (widget.extraWidgetBefore != null &&
          widget.extraWidgetBeforeSticky == false)
        widget.extraWidgetBefore ?? SizedBox.shrink(),
      ...List<Widget>.generate(
        widget.items.length,
        (int index) {
          T item = widget.items[index];
          bool selected = widget.getSelected(item);
          String label = widget.getLabel(item);
          Widget? avatar =
              widget.getAvatar == null ? null : widget.getAvatar!(item);
          double opacity = 1;
          if (item is Budget && item.archived == true ||
              item is Objective && item.archived == true) {
            if (selected) {
              opacity = 0.6;
            } else {
              opacity = 0.3;
            }
          }
          return Opacity(
            opacity: opacity,
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 5),
              child: Material(
                color: Colors.transparent,
                child: Tappable(
                  onLongPress: () {
                    if (widget.onLongPress != null) widget.onLongPress!(item);
                  },
                  color: Colors.transparent,
                  child: Theme(
                    data: Theme.of(context)
                        .copyWith(canvasColor: Colors.transparent),
                    child: ChoiceChip(
                      avatar: avatar == null
                          ? null
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.max,
                              children: [
                                avatar,
                              ],
                            ),
                      labelPadding: avatar == null
                          ? null
                          : EdgeInsetsDirectional.only(
                              start: 5, end: 10, top: 1, bottom: 1),
                      padding: avatar == null
                          ? null
                          : EdgeInsetsDirectional.only(
                              start: 10, top: 7, bottom: 7),
                      showCheckmark: widget.allowMultipleSelected == true &&
                          avatar == null,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: widget.backgroundColor,
                      selectedColor: widget.getCustomSelectedColor != null &&
                              widget.getCustomSelectedColor!(item) != null
                          ? widget.getCustomSelectedColor!(item)
                          : widget.selectedColor ??
                              (appStateSettings["materialYou"]
                                  ? null
                                  : (Theme.of(context).brightness ==
                                          Brightness.light
                                      ? dynamicPastel(
                                          context,
                                          getColor(
                                              context, "lightDarkAccentHeavy"),
                                          inverse: true,
                                          amount: 0.05)
                                      : getColor(
                                          context, "lightDarkAccentHeavy"))),
                      side: widget.getCustomBorderColor == null ||
                              widget.getCustomBorderColor!(item) == null ||
                              widget.getCustomBorderColor!(item) == null
                          ? null
                          : BorderSide(
                              color: widget.getCustomBorderColor!(item)!,
                            ),
                      label: TextFont(
                        text: label,
                        fontSize: 15,
                      ),
                      selected: selected,
                      onSelected: (bool selected) {
                        widget.onSelected(item);
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ).toList(),
      if (widget.extraWidgetAfter != null)
        widget.extraWidgetAfter ?? SizedBox.shrink(),
    ];

    EdgeInsetsDirectional scrollPadding = widget.padding ??
        EdgeInsetsDirectional.only(
          start: widget.extraWidgetBeforeSticky == true &&
                  widget.extraWidgetBefore != null
              ? (widget.extraHorizontalPadding ?? 0) + 3
              : (widget.extraHorizontalPadding ?? 0) + 18,
          end: (widget.extraHorizontalPadding ?? 0) + 18,
        );

    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8),
      child: Stack(
        children: [
          children.length > 0
              ? IgnorePointer(
                  child: Visibility(
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Opacity(
                      opacity: 0,
                      child: WidgetSize(
                        onChange: (Size size) {
                          setState(() {
                            heightOfScroll = size.height;
                          });
                        },
                        child: widget.extraWidgetBefore == null &&
                                widget.extraWidgetBeforeSticky == false
                            ? children[0]
                            : children[1],
                      ),
                    ),
                  ),
                )
              : SizedBox.shrink(),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: widget.wrapped ? double.infinity : heightOfScroll),
            child: Row(
              children: [
                if (widget.extraWidgetBefore != null &&
                    widget.extraWidgetBeforeSticky)
                  SizedBox(
                    height: heightOfScroll,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                          start: (widget.extraHorizontalPadding ?? 0) + 18),
                      child: widget.extraWidgetBefore ?? SizedBox.shrink(),
                    ),
                  ),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: widget.wrapped
                        ? Padding(
                            padding: widget.padding ??
                                EdgeInsetsDirectional.symmetric(
                                    horizontal:
                                        (widget.extraHorizontalPadding ?? 0) +
                                            18),
                            child: Wrap(
                              runSpacing: 10,
                              children: [
                                for (Widget child in children)
                                  SizedBox(height: heightOfScroll, child: child)
                              ],
                            ),
                          )
                        : LinearGradientFadedEdges(
                            enableBottom: false,
                            enableEnd: false,
                            enableTop: false,
                            enableStart: widget.extraWidgetBeforeSticky &&
                                widget.extraWidgetBefore != null,
                            child: SizedBox(
                              height: heightOfScroll,
                              child: widget.scrollablePositionedList == false
                                  ? SingleChildScrollView(
                                      child: Row(
                                        children: children,
                                        mainAxisAlignment:
                                            MainAxisAlignment.start,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                      ),
                                      padding: scrollPadding,
                                      scrollDirection: Axis.horizontal,
                                    )
                                  : ScrollablePositionedList.builder(
                                      itemCount: children.length,
                                      itemBuilder: (context, index) =>
                                          children[index],
                                      itemScrollController:
                                          itemScrollController,
                                      scrollOffsetController:
                                          scrollOffsetController,
                                      padding: directionalityReverse(context) ==
                                              -1
                                          ? EdgeInsets.zero
                                          : convertEdgeInsetsDirectionalToEdgeInsets(
                                              context, scrollPadding),
                                      scrollDirection: Axis.horizontal,
                                      shrinkWrap: true,
                                      // physics:
                                      //     isDoneAnimation ? ScrollPhysics() : BouncingScrollPhysics(),
                                    ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }
}

class SelectChipsAddButtonExtraWidget extends StatelessWidget {
  const SelectChipsAddButtonExtraWidget({
    required this.openPage,
    this.onTap,
    this.iconData,
    super.key,
  });
  final Widget? openPage;
  final IconData? iconData;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AddButton(
      icon: iconData,
      onTap: onTap ?? () {},
      width: 40,
      margin: EdgeInsetsDirectional.symmetric(horizontal: 5, vertical: 0),
      openPage: openPage,
      borderRadius: 8,
    );
  }
}
