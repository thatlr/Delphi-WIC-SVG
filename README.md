# Delphi WIC + SVG images
Provides two TGraphic descendants to handle image files:

- TWicImage
- TSvgImage

## TWicImage
Implements a TGraphic descendant which supports the following picture formats via Windows Imaging Components (WIC):
  - BMP
  - GIF
  - ICO
  - JPEG
  - PNG
  - TIFF
  - Windows Media Photo / HD Photo

https://learn.microsoft.com/en-us/windows/win32/wic

Notes:
  - TWICImage requires COM.
  - Drawing: When possible, transparent WIC images are alpha-blended over the existing background. Else (on printers),
    a white background is used.

Based on Vcl.Graphics.pas from Delphi 10.1, but is really a complete reimplementation:
  - All methods are cleaned up and/or are restructured.
  - Error-checking at all GDI and WIC calls.
  - Setting up FImagingFactory is now thread-safe.
  - The original image data is not retained, the resulting WIC bitmap is kept.
  - In the VCL implementation, TWICImage.Draw() relies on TBitmap.Draw(). But this does not correctly handle
    transparency, as it does not check if the target device driver supports AlphaBlend (which most printer drivers
    do not). Therefore, GDI DIB sections are employed as render cache.

## TSvgImage

Implements a TGraphic descendant which supports the following picture formats:
  - SVG
  - SVGZ

https://learn.microsoft.com/en-us/windows/win32/direct2d/svg-support

Notes:
- TSvgImage does not require COM.
- TSvgImage is registered for .svg and .svgz in the initialization section of the unit. For the SVG formats to be available
  at design time (i.e. with TPicture on a form), you need to include this unit in a design-time package and install the package in the IDE.
- Drawing: When possible, SVG images are alpha-blended over the existing background. Else (on printers), a white
  background is used.
- The Windows Direct2D SVG implementation currently ignores "text" elements.
  https://learn.microsoft.com/en-us/windows/win32/direct2d/svg-support
  https://www.w3.org/TR/2011/REC-SVG11-20110816/text.html#TextElement
- Direct2D does not draw SVG images directly to a display or a printer:
  https://learn.microsoft.com/en-us/windows/win32/Direct2D/direct2d-and-gdi-interoperation-overview
  "When you use an ID2D1DCRenderTarget, it renders Direct2D content to an internal bitmap, and then renders the bitmap
  to the DC with GDI."
  This means that SVG is no replacement for EMF (Enhanced Metafile): When creating a print job, instead of a few drawing
  commands, a whole bitmap is sent to the printer driver. As a typical use-case for EMF is to draw scalable graphic elements
  without hiding already existing output in the whole output rectangle, SVG cannot replace EMF as s vector graphics format
  for printing applications (at least not with this Direct2D technology).

## Notes

- Due to the use of an intermediate bitmap as a cache, both classes draw anti-aliased images.
- Printer drivers generally do not support transparency, even drivers like the Zebra ZDesigner which prints one large
  bitmap per page. While this can be partially worked around with MaskBlt (if even implemented by the driver), the
  resulting print job is still much larger than with EMF and the printed image looks terrible on monochrome printers.
  Therefore, the ability to use MaskBlt is disabled in the source via "ifdef".
- The implementation of both classes use GDI DIB sections as cache for the image to be rendered. This intermediate bitmap
  is already scaled and rotated, and is therefore drawn to the GDI device context as fast as possible. This makes it a
  good fit to generate large multi-page print jobs with such images, as also speed up the drawing on screen.
- Do not try to handle the transparent .bmp format (DIBV5) as file or as clipboard format. While DIBV5 files are read
  correctly by a number of applications, there is nearly no working support for DIBV5 format over the clipboard.
  Instead, just use PNG as this is well handled by a wide range of applications.
- The VCL TBitmap class mishandles transparency in various ways (look at the comments in WindowsImaging.pas, as also in
  demo/MainForm.pas). Try to avoid it.
- The Direct2D header files in the Windows SDK are special, as they provide definitions of COM interfaces, but are in
  some way imcompatible to COM (as the implementation is done directly in C++):
  * For overloaded methods, the order of the methods in the VMT is different from the order in the header file.
  * The MSVC C++ handling of small structs as return values is different than COM expects ("The oracle always tells the truth, even when it is wrong: COM method calls with a user-defined type as a return value" https://devblogs.microsoft.com/oldnewthing/20220113-00/?p=106152).
    To handle this, if the return type is a "struct" and if its size is at most 32/64 bit, the Delphi method declaration must insert it as an "out" parameter in the first position.
    
    For example, for ID2D1Bitmap::GetPixelFormat() the header file d2d1.h contains:
    
        STDMETHOD_(D2D1_PIXEL_FORMAT, GetPixelFormat)() CONST PURE;
    
    The equivalent declaration in Delphi is:
    
        procedure GetPixelFormat(out pixelFormat: TD2D1_PIXEL_FORMAT); stdcall;

## Tested with:
- Delphi XE
- Delphi 10.1.2 Berlin: 32bit and 64bit
- Delphi 12.1 Athens: 32bit and 64bit
- Delphi 13.2 Florence: 32bit and 64bit
