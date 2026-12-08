import 'package:flutter/material.dart';

/// The search over own meals: the list's and the pickers' (D1, D5 of the
/// assignment 2026-12-08-va-recipes). Words of a name, an ingredient, a step
/// or a tag, Polish letters or not.
class RecipeSearchField extends StatelessWidget {
  const RecipeSearchField({super.key, required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('recipe-search'),
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Szukaj: nazwa, składnik, krok, tag',
        prefixIcon: const Icon(Icons.search),
        isDense: true,
        suffixIcon: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Wyczyść',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
      ),
    );
  }
}
