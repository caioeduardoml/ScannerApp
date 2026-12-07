import 'dart:io';
import 'package:flutter/material.dart';
import 'package:scanner_app/features/scanner/domain/entities/scanned_page.dart';

/// Faixa horizontal de miniaturas das paginas da sessao atual + botao de adicionar pagina.
class PageThumbnailStrip extends StatelessWidget {
  const PageThumbnailStrip({
    super.key,
    required this.pages,
    required this.selectedIndex,
    required this.onSelectPage,
    required this.onAddPage,
  });

  final List<ScannedPage> pages;
  final int selectedIndex;
  final ValueChanged<int> onSelectPage;
  final VoidCallback onAddPage;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 86,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: pages.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          if (index == pages.length) {
            return _AddPageTile(onTap: onAddPage);
          }

          final page = pages[index];
          final isSelected = index == selectedIndex;

          return _PageThumbnailTile(
            imagePath: page.displayImagePath,
            pageNumber: index + 1,
            isSelected: isSelected,
            onTap: () => onSelectPage(index),
          );
        },
      ),
    );
  }
}

class _PageThumbnailTile extends StatelessWidget {
  const _PageThumbnailTile({
    required this.imagePath,
    required this.pageNumber,
    required this.isSelected,
    required this.onTap,
  });

  final String imagePath;
  final int pageNumber;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 62,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? const Color(0xFF00E5A0) : Colors.white24,
            width: isSelected ? 2.2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(imagePath),
              fit: BoxFit.cover,
              cacheWidth: 160,
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: const BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.only(topLeft: Radius.circular(6)),
                ),
                child: Text(
                  '$pageNumber',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPageTile extends StatelessWidget {
  const _AddPageTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1C1C1E),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 62,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white24),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_a_photo_outlined, color: Color(0xFF00E5A0), size: 22),
              SizedBox(height: 4),
              Text(
                'Nova',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
