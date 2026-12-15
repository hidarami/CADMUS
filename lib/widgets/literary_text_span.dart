import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../models/editor_block.dart';
import '../models/literary_content.dart';

TextSpan literaryTextSpan(
  TextBlock block,
  TextStyle baseStyle, {
  TapGestureRecognizer Function(String url)? linkRecognizer,
}) {
  if (block.formats.isEmpty) {
    return TextSpan(text: block.text, style: baseStyle);
  }
  return TextSpan(
    style: baseStyle,
    children: [
      for (final (text, attrs) in textRuns(block))
        TextSpan(
          text: text,
          style: baseStyle.copyWith(
            fontWeight: attrs.bold ? FontWeight.w700 : null,
            fontStyle: attrs.italic ? FontStyle.italic : null,
            decoration: TextDecoration.combine([
              if (attrs.underline || attrs.link != null)
                TextDecoration.underline,
              if (attrs.strikethrough) TextDecoration.lineThrough,
            ]),
            backgroundColor: attrs.highlight == null
                ? null
                : (baseStyle.color ?? attrs.highlight!).withValues(alpha: 0.18),
          ),
          recognizer: attrs.link == null
              ? null
              : linkRecognizer?.call(attrs.link!),
        ),
    ],
  );
}
