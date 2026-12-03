unit WindowsImaging;

{
  TWICImage
  =========

  Implements a TGraphic descendant which supports the following picture formats:
  - BMP
  - GIF
  - ICO
  - JPEG
  - PNG
  - TIFF
  - Windows Media Photo / HD Photo

  Notes:
  * TWICImage requires COM.

  * Drawing: When possible, transparent WIC images are alpha-blended over the existing background. Else (on printers),
    a white background is used.

  Based on Vcl.Graphics.pas from Delphi 10.1.

  Changes:
  - Code of all methods is cleaned up.
  - Error-checking is added at all GDI and WIC calls.
  - Setting up FImagingFactory is now thread-safe.
  - The decoding happens only once, and the resulting bitmap is kept. The original image data is not retained.
  - In the VCL implementation, TWICImage.Draw() relies on TBitmap.Draw(). But this does not correctly handle
    transparency, as it does not check if the target device driver supports AlphaBlend (which most printer drivers
    do not).


  TSvgImage
  =========

  Implements a TGraphic descendant which supports the following picture formats:
  - SVG
  - SVGZ

  Notes:
  * TSvgImage does not require COM.

  * TSvgImage is registered for .svg and .svgz in the initialization section (using a class constructor does not work
    as the TSvgImage class is not explicitly referenced when the unit is included in a design-time package). To use
	the SVG formats at design time (i.e. with TPicture), you need to include this unit in a design-time package and
	install the package in the IDE.

  * Drawing: When possible, SVG images are alpha-blended over the existing background. Else (on printers), a white
    background is used.

  * The Windows SVG implementation currently ignores "text" elements.
    https://learn.microsoft.com/en-us/windows/win32/direct2d/svg-support
    https://www.w3.org/TR/2011/REC-SVG11-20110816/text.html#TextElement

  * SVG images are not drawn *directly* to a display or a printer:
    https://learn.microsoft.com/en-us/windows/win32/Direct2D/direct2d-and-gdi-interoperation-overview
    "When you use an ID2D1DCRenderTarget, it renders Direct2D content to an internal bitmap, and then renders the bitmap
    to the DC with GDI."
    This means that SVG is no replacement for EMF (Enhanced Metafile): When creating a print job, instead of a few drawing
    commands, a whole bitmap is sent to the printer driver. As a typical use-case for SVG is to draw on top of the background,
    support of transparency by the target device is essential. But printer drivers generally do not support transparency,
    even drivers like the Zebra ZDesigner which prints one large bitmap per page. While this can be partially worked
    around with MaskBlt (if even implemented by the driver), the resulting print job is still much larger than with EMF.


  TWICImage + TSvgImage:
  ======================
  * Due to the use on an intermediate bitmap as cache, both classes draw anti-aliased images.
  * When a TPicture component is loading its picture from the dfm file (or from the binary resource at runtime), it is
    searching the class to load & display the picture via the unqualified class name (for example, 'TJPEGImage').
    This search is done in TFileFormatsList.FindClassName: It iterates backwards through the registered file formats,
    until a class with the desired name is found (the classname is compared case-sensitive).
    Then, an instance of this class is created, and ReadData() is called on the new instance. The implementation of
    ReadData in TGraphic just calls LoadFromStream, but it could be overwritten by the TGraphic descendant.
  * There is no need to override TGraphic.ReadData or TGraphic.WriteData (both are called by TPicture.ReadData or
    TPicture.WriteData, respectively). TGraphic's default implementation calls LoadFromStream / SaveToStream, which is
	sufficient as TReader.DefineBinaryProperty() creates a memory stream containning only the data saved for Picture.Data in
	the resource/dfm file. So LoadFromStream can read until EOF when called from TGraphic.ReadData.


  TWICImage + TSvgImage: Transparent images on printers
  =====================================================
  Most (all?) printers do not support transparency in bitmaps, as the interpreters of the various printing languages
  (like PCL, ESC/P, PostScript, ZPL) in the devices would need to handle this (by supporting the alpha channel in
  bitmap data).

  * Most printer drivers do not support AlphaBlend. The workaround with MaskBlt does also not work on most printers, and
    if it works, the result is not the same (as there is no mixing of existing pixels with the image pixels).
    For example, with ZPL, while something is printed, the dithering of colors in the image to black/white is not
    properly done, making it nearly useless.
    Ricoh laser printers print nothing for MaskBlt (why?).
    Unfortunately, there is no way to determine if the driver supports MaskBlt.
  * PostScript does not support transparency in bitmaps, and at least Microsoft's PostScipt driver does nothing for
    MaskBlt (why?).
  *	While PDF *does* support transparency in images, "Microsoft Print to PDF" claims to not support AlphaBlend. At
    least, MaskBlt *is* fully working.

  https://community.adobe.com/t5/acrobat-discussions/images-become-opaque-when-printing-from-publisher-365-to-adobe-pdf-printer/m-p/10002388

  So, the only driver fully supporting MaskBlt() seems to be 'Microsoft Print To PDF' while any other driver may screw
  it up in one way or the other.


  ~~~~~~~~~~

  https://learn.microsoft.com/en-us/windows/win32/wic/-wic-about-windows-imaging-codec

  The Windows Imaging Component (WIC) is an extensible platform that provides low-level API for digital images.
  WIC supports the standard web image formats, high dynamic range images, and raw camera data. WIC also supports
  additional features such as:

  - Built-in support for standard metadata formats
  - Extensible framework for image codecs, pixel formats, and metadata formats.
  - Wide range of pixel format support.
  - High-color support; including 30-bit extended range, 30-bit high precision, and 48-bit high precision and wide
    gamut pixel formats.
  - Progressive image decoding.


  https://learn.microsoft.com/en-us/windows/win32/wic/-wic-howwicworks
  https://learn.microsoft.com/en-us/windows/win32/wic/what-s-new-in-wic-for-windows-8-1

  In Windows 7, all in-box WIC codecs have been updated to support MTAs, including JPEG, TIFF, PNG, GIF, ICO, and BMP.


  https://dwayneneed.github.io/wpf/2008/06/20/implementing-a-custom-bitmapsource.html

  "Components that implement this interface can be connected together in a graph to pull imaging data through.
  For example:

  File or Stream -> Decoder -> Clipper -> Cached Bitmap

  Once the bitmap processing graph is configured, the data flow is initiated by calling CopyPixels on the component
  at the front of the graph. CopyPixels instructs the component to produce pixels according to its algorithm - this
  may involve decoding a portion of a JPEG stored on disk, copying a block of memory, or even analytically computing
  a complex gradient."


  Direct2D wrappers:
    Heavily corrected from https://github.com/CMCHTPC/DelphiDX12
}

{$include LibOptions.inc}

{$undef SIMPLE_CLIPBOARD}

{$undef UseMaskBltForTransparentImages}

interface

uses
  Windows,
  ActiveX,
  Classes,
  Graphics,
  DX12.WinCodec,
  SVGImage
  {$ifdef SIMPLE_CLIPBOARD}, SimpleClipboard {$endif}
  ;

type
  TRotation = SVGImage.TRotation;

  TWICImageFormat = (wifBmp, wifIco, wifPng, wifJpeg, wifGif, wifTiff, wifWMPhoto, wifOther);

  // TWICImage is based on "Windows Imaging Component" https://learn.microsoft.com/en-us/windows/win32/api/_wic/
  // See also: https://learn.microsoft.com/en-us/windows/win32/wic/what-s-new-in-wic-for-windows-8-1
  //
  // Requires COM (no problem in the main thread of VCL apps, but must be initialized explicitly in console apps and threads/tasks).
  //
  // Note: TGraphic.Transparent designates color-keyed transparency. True transparency is expressed by TGraphic.SupportsPartialTransparency.
  TWICImage = class (TGraphic)
  private type
    TBitmapFmt = (bfOpaque, bfOpaqueWithMask, bfStraightBGRA, bfPremultBGRA);

    IBitmap = interface
      function AcquireDC(hDst: HDC): HDC;
      procedure ReleaseDC(DC: HDC);
      function MaskHandle: HBITMAP;
      function GetData(out Header: TBitmapInfoHeader): pointer;
      function Rotation: TRotation;
      function BitmapFmt: TWICImage.TBitmapFmt;
      function Width: uint32;
      function Height: uint32;
      procedure AssignTo(Dest: TBitmap);
    end;

  strict private
    FWicBitmap: IWICBitmap;				// WIC image
    FDPI: double;						// from FWicBitmap: resolution [pixel/inch], might be used to calculate the physical dimensions of a picture
    FWidth, FHeight: uint32;			// from FWicBitmap: dimensions [pixel]
    FWithAlpha: boolean;				// from FWicBitmap: true if the pixel format has an alpha channel
    FBitsPerPixel: byte;				// from FWicBitmap: number of bits for one pixel
    FRotation: TRotation;				// initially zero, controls drawing + Width + Height + SaveToStream + SaveToClipboardFormat + AssignTo
    FEncodingFormat: TGUID;				// file format used by SaveToStream + SaveToClipboardFormat + AssignTo
    FBitmap: IBitmap;					// scaled & rotated bitmap for repeated drawing & printing

    procedure GetImageProps;
    function RequireBitmap(Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt): IBitmap;
    procedure MakeEmpty;

    // properties:
    function GetImageFormat: TWICImageFormat;
    procedure SetImageFormat(const Value: TWICImageFormat);
    function GetHandle: IWicBitmapSource;
    procedure SetRotation(Value: TRotation);

    class var
      FImagingFactory: IWICImagingFactory;
      FComInMainThread: (cimUnknown, cimChecked, cimNeedUninit);

    class constructor Create;
    class destructor Destroy;
    class procedure MakeTransparentPixelsWhite(Pixels: PRGBQUAD; Count: uint32); overload; static;
    class procedure MakeTransparentPixelsWhite(Header: PBitmapV5Header; Size: uint32); overload; static;
  private
    class property ImagingFactory: IWICImagingFactory read FImagingFactory;
  protected
    // implementation of TGraphic methods:
    procedure AssignTo(Dest: TPersistent); override;
    procedure Draw(Canvas: TCanvas; const Rect: TRect); override;
    procedure DrawTransparent(Canvas: TCanvas; const Rect: TRect; Opacity: byte); override;
    function GetEmpty: boolean; override;
    function GetHeight: integer; override;
    function GetWidth: integer; override;
    procedure SetHeight(Value: integer); override;
    procedure SetWidth(Value: integer); override;
    function GetSupportsPartialTransparency: boolean; override;
  public
    constructor Create; override;

    procedure Assign(Source: TPersistent); override;

    procedure LoadFromStream(Stream: TStream); override;
    procedure SaveToStream(Stream: TStream); override;

    procedure LoadFromClipboardFormat(AFormat: Word; AData: THandle; APalette: HPALETTE); override;
    procedure SaveToClipboardFormat(var AFormat: Word; var AData: THandle; var APalette: HPALETTE); override;

    {$ifdef SIMPLE_CLIPBOARD}
    procedure SaveToClipboard(Clip: TSimpleClipboard; ImageFormat: TWICImageFormat; ClipboardFormat: uint32);
    {$endif}

    procedure LoadFromMemory(const Info: TBitmapInfoHeader; Pixels: pointer; AlphaFormat: TAlphaFormat);

    property Handle: IWicBitmapSource read GetHandle;
    property ImageFormat: TWICImageFormat read GetImageFormat write SetImageFormat;
    property EncodingFormat: TGUID read FEncodingFormat write FEncodingFormat;
    property Rotation: TRotation read FRotation write SetRotation;
    property BitsPerPixel: byte read FBitsPerPixel;
    property DPI: double read FDPI;
    property WithAlpha: boolean read FWithAlpha;
  end;


  // TSvgImage is based on the SVG support in Direct2D. Supported formats: SVG, SVGZ
  //
  // Requires Windows 10 Creators Update / Windows Server ???
  //
  // [Note: TGraphic.Transparent designates color-keyed transparency. True transparency is expressed by TGrphic.SupportsPartialTransparency.]
  TSvgImage = class(TGraphic)
  strict private
    FSVG: ISVG;
    FBitmap: TWICImage.IBitmap;			// scaled & rotated bitmap for repeated drawing & printing
    FPixelSize: TSize;                  // initially set from the SVG width+height respective from the viewbox, used when creating a bitmap in AssignTo
    FRotation: TRotation;				// initially zero, controls drawing + Width + Height + SaveToStream + SaveToClipboardFormat + AssignTo

    function RequireBitmap(Width, Height: uint32; Rotation: TRotation; BitmapFmt: TWICImage.TBitmapFmt): TWICImage.IBitmap;
    procedure MakeEmpty;

    // properties:
    procedure SetRotation(Value: TRotation);
  strict protected
    // implementation of TGraphic methods:
    procedure AssignTo(Dest: TPersistent); override;
    procedure Draw(Canvas: TCanvas; const Rect: TRect); override;
    procedure DrawTransparent(Canvas: TCanvas; const Rect: TRect; Opacity: byte); override;
    function GetEmpty: boolean; override;
    function GetHeight: integer; override;
    function GetWidth: integer; override;
    procedure SetHeight(Value: integer); override;
    procedure SetWidth(Value: integer); override;
    function GetSupportsPartialTransparency: boolean; override;
  public
    procedure Assign(Source: TPersistent); override;
    procedure AssignSVG(SVG: ISVG);

    procedure LoadFromStream(Stream: TStream); override;
    procedure SaveToStream(Stream: TStream); override;

    procedure LoadFromClipboardFormat(AFormat: Word; AData: THandle; APalette: HPALETTE); override;
    procedure SaveToClipboardFormat(var AFormat: Word; var AData: THandle; var APalette: HPALETTE); override;

    {$ifdef SIMPLE_CLIPBOARD}
    procedure SaveToClipboard(Clip: TSimpleClipboard);
    {$endif}

    property Rotation: TRotation read FRotation write SetRotation;

    const
      ClipboardFmt = 'Scalable Vector Graphics';
  end;


{############################################################################}
implementation
{############################################################################}

uses
  Types,
  Consts,
  SysUtils;

{$if (ord(TRotation.r0)   <> ord(WICBitmapTransformRotate0))
  or (ord(TRotation.r90)  <> ord(WICBitmapTransformRotate90))
  or (ord(TRotation.r180) <> ord(WICBitmapTransformRotate180))
  or (ord(TRotation.r270) <> ord(WICBitmapTransformRotate270))
}
  {$message error 'TRotation: Wrong definition'}
{$ifend}

type
  TBitmapFmt = TWICImage.TBitmapFmt;
  IBitmap = TWICImage.IBitmap;

  TRequireBitmap = function (Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt): IBitmap of object;

  // Stores a 32bit/pixel image as DIB.
  TCacheBitmap = class sealed(TInterfacedObject, IBitmap)
  strict private const FPixelBytes = 4;
  strict private
    FHeader: TBitmapInfoHeader;
    FMemMapHandle: THandle;			// CreateFileMapping handle, representing backing memory of the bitmap, used with CreateDIBSection
    FPixels: pointer;				// pointer to the pixels stored in the memory referenced by FMemMapHandle
    FMaskHandle: HBITMAP;			// DIB section handle, containing a monochrome bitmap for MaskBlt
    FRotation: TRotation;			// from construction: rotation of the cached image
    FBitmapFmt: TBitmapFmt;			// from construction: transparency format of the cached image

    {$ifdef UseMaskBltForTransparentImages}
    procedure CreateMask;

    class procedure AddWhite(Pix: PRGBQuad; White: byte); static;
    class function ReverseBytes(v: uint32): uint32; static;
    {$endif}

    class procedure DrawTransparent(hDst: HDC; const Bitmap: TWICImage.IBitmap; const Pos: TPoint; const PixelSize: TSize; Opacity: byte); static;
    class procedure DrawOpaque(hDst: HDC; const Bitmap: TWICImage.IBitmap; const Pos: TPoint; const PixelSize: TSize); static;
    class procedure DrawMasked(hDst: HDC; const Bitmap: TWICImage.IBitmap; const Pos: TPoint; const PixelSize: TSize); static;

    constructor Create(Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt);
  private
    //>> IBitmap
    function AcquireDC(hDst: HDC): HDC;
    procedure ReleaseDC(DC: HDC);
    function MaskHandle: HBITMAP;
    function GetData(out Header: TBitmapInfoHeader): pointer;
    function Rotation: TRotation;
    function BitmapFmt: TBitmapFmt;
    function Width: uint32;
    function Height: uint32;
    procedure AssignTo(Dest: TBitmap);
    //<< IBitmap
  public
    constructor CreateFromWIC(const Src: IWICBitmap; HasAlpha: boolean; Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt);
    constructor CreateFromSVG(const Src: ISVG; Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt);
    destructor Destroy; override;

    class procedure Draw(hDst: HDC; const Rect: TRect; Opacity: byte; ImageHasAlpha: boolean; Rotation: TRotation; RequireBitmap: TRequireBitmap); static;

    class function AddRotation(r1, r2: TRotation): TRotation; static; inline;
    class function IsOddRotation(r: TRotation): boolean; static; inline;
  end;


  IMyFormatConverter = interface(IWICBitmapSource)
    ['{AA693D6C-9B5A-4AAD-BCD4-32E3D03EFA61}']
    function Initialize(Source: IWICBitmapSource; HasAlpha: boolean; BitmapFmt: TBitmapFmt): HResult;
  end;


  // Implements a IWICBitmapSource for the render pipeline which handles the removal of alpha by blending the image over
  // a white background.
  // Its strange that the WIC format converter does not provide a defined way to handle transparency when converting
  // from a pixel format with alpha to a format without. Sometimes, it uses black and sometimes it uses white in such case.
  TMyFormatConverter = class sealed (TInterfacedObject, IMyFormatConverter)
  strict private
    FSource: IWICBitmapSource;
    FWidth, FHeight: uint32;
    FNeedBlending: boolean;
    class procedure AddWhiteInRow(Pix: PRGBQuad; Count: int32); static;
  public
    // >> IMyFormatConverter
    function Initialize(Source: IWICBitmapSource; HasAlpha: boolean; DestFmt: TBitmapFmt): HResult;
    function GetSize(out Width, Height: UINT): HResult; stdcall;
    function GetPixelFormat(out PixelFormat: TWICPixelFormatGUID): HResult; stdcall;
    function GetResolution(out DpiX, DpiY: double): HResult; stdcall;
    function CopyPalette(Palette: IWICPalette): HResult; stdcall;
    function CopyPixels(Rect: PWICRect; Stride: UINT; BufferSize: UINT; Buffer: PByte): HResult; stdcall;
    // << IWICBitmapSource
  end;


function InvalidOperation(const Str: string): Exception; overload;
begin
  Result := EInvalidGraphicOperation.Create(Str);
end;


function InvalidOperation(Err: HResult): Exception; overload;
begin
  Result := EInvalidGraphicOperation.Create(SysErrorMessage(Cardinal(Err)));
end;


procedure WicCheck(Result: HRESULT);
begin
  if ActiveX.Failed(Result) then
    raise InvalidOperation(Result);
end;


procedure GdiCheck(Result: BOOL);
begin
  if not Result then
    raise Exception.Create('GDI call failed');
end;


procedure SwapInt32(var a, b: int32); inline;
var
  tmp: int32;
begin
  tmp := a;
  a := b;
  b := tmp;
end;


procedure SwapUInt32(var a, b: uint32); inline;
var
  tmp: uint32;
begin
  tmp := a;
  a := b;
  b := tmp;
end;


{ TMyFormatConverter }

function TMyFormatConverter.Initialize(Source: IWICBitmapSource; HasAlpha: boolean; DestFmt: TBitmapFmt): HResult;
const
  PixelFormats: array [TBitmapFmt] of PGUID = (
    {bfOpaque}         @GUID_WICPixelFormat32bppBGR,
    {bfOpaqueWithMask} @GUID_WICPixelFormat32bppPBGRA,	// create mask & apply white background
    {bfStraightBGRA}   @GUID_WICPixelFormat32bppBGRA,
    {bfPremultBGRA}    @GUID_WICPixelFormat32bppPBGRA
  );
begin
  if Source = nil then
    exit(E_INVALIDARG);

  FNeedBlending := HasAlpha and (DestFmt = TBitmapFmt.bfOpaque);

  Result := Source.GetSize(FWidth, FHeight);
  if ActiveX.Failed(Result) then
    exit;

  if FNeedBlending then
    // need to blend over white => convert always to 32bpp PBGRA:
    Result := WICConvertBitmapSource(GUID_WICPixelFormat32bppPBGRA, Source, FSource)
  else
    // standard WIC conversion:
    Result := WICConvertBitmapSource(PixelFormats[DestFmt]^, Source, FSource);
end;


function TMyFormatConverter.GetSize(out Width, Height: UINT): HResult;
begin
  Width := FWidth;
  Height := FHeight;
  Result := S_OK;
end;


function TMyFormatConverter.GetPixelFormat(out PixelFormat: TGUID): HResult;
begin
  if FNeedBlending then begin
    // converts via 32bpp PBGRA to 32bpp BGR (opaque, no alpha channel)
    PixelFormat := GUID_WICPixelFormat32bppBGR;
    exit(S_OK);
  end;
  Result := FSource.GetPixelFormat(PixelFormat);
end;


function TMyFormatConverter.GetResolution(out DpiX, DpiY: double): HResult;
begin
  Result := FSource.GetResolution(DpiX, DpiY);
end;


function TMyFormatConverter.CopyPalette(Palette: IWICPalette): HResult;
const
  WINCODEC_ERR_PALETTEUNAVAILABLE = HResult($88982f45);
begin
  Result := WINCODEC_ERR_PALETTEUNAVAILABLE;
end;


// Helper for CopyPixels: Converts all pixels in a row from PBGRA to BGR, by adding the inverted alpha to all channels.
// Saturated addition for each channel is needed, as channel values could be one too large due to rounding in Direct2D/WIC.
class procedure TMyFormatConverter.AddWhiteInRow(Pix: PRGBQuad; Count: int32);
const
  Mask: array [0..3] of uint32 = ($03030303, $07070707, $0B0B0B0B, $0F0F0F0F);
asm
  // 32bit: EAX = Pix, EDX = Count (first 3 integer parameters: EAX, EDX, ECX)
  // 64bit: RCX = Pix, EDX = Count  (first 4 integer parameters: RCX, RDX, R8, R9 / XMM0..3; RAX+R10+R11+XMM4+XMM5 can be freely used)

  {$if sizeof(pointer) = 8}

  MOVDQU XMM0, Mask             // load shuffle indexes (4 x 4 bytes)

  JMP @@2
@@1:
  // 4 pixel/loop, nearly always on aligned addresses
  MOVDQU XMM1, [RCX]            // load 128 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVDQU [RCX], XMM1            // store 128 bit
  ADD RCX, 16
@@2:
  SUB RDX, 4
  JGE @@1

  ADD RDX, 4                     // undo last SUB

  JMP @@4
@@3:
  // 1 pixel/loop, backwards
  MOVD XMM1, [RCX + RDX * 4]    // load 32 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVD [RCX + RDX * 4], XMM1    // store 32 bit
@@4:
  DEC RDX
  JGE @@3

  {$else}

  MOVDQU XMM0, Mask             // load shuffle indexes (4 x 4 bytes)

  JMP @@2
@@1:
  // 4 pixel/loop, nearly always on aligned addresses in EAX and EDX
  MOVDQU XMM1, [EAX]            // load 128 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVDQU [EAX], XMM1            // store 128 bit
  ADD EAX, 16
@@2:
  SUB EDX, 4
  JGE @@1

  ADD EDX, 4                    // undo last SUB

  JMP @@4
@@3:
  // 1 pixel/loop, backwards
  MOVD XMM1, [EAX + EDX * 4]    // load 32 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVD [EAX + EDX * 4], XMM1    // store 32 bit
@@4:
  DEC EDX
  JGE @@3

  {$ifend}
end;


function TMyFormatConverter.CopyPixels(Rect: PWICRect; Stride, BufferSize: UINT; Buffer: PByte): HResult;
var
  Width, Height: int32;
  row: int32;
begin
  Result := FSource.CopyPixels(Rect, Stride, BufferSize, Buffer);
  if ActiveX.Failed(Result) or not FNeedBlending then
    exit;

  // CopyPixels filled <Buffer> with pixels from the area <SrcRect>, <Height> rows with <Witdh> pixels each.
  // The start of the rows is <Stride> bytes apart.
  // FSource will provide 32bppPBGRA pixels, as set in Initialize.
  // Also, TWicImage will always requests a 32bpp format (parameter <DestFmt>).

  if Rect <> nil then begin
    Width := Rect.Width;
    Height := Rect.Height;
  end
  else begin
    Width := FWidth;
    Height := FHeight;
  end;

  for row := 0 to Height - 1 do begin
    self.AddWhiteInRow(PRGBQuad(Buffer), Width);
    inc(Buffer, Stride);
  end;

  Result := S_OK;
end;


{ TCacheBitmap }

class function TCacheBitmap.AddRotation(r1, r2: TRotation): TRotation;
begin
  byte(Result) := (byte(r1) + byte(r2)) mod 4;
end;


class function TCacheBitmap.IsOddRotation(r: TRotation): boolean;
begin
  Result := (r = TRotation.r90) or (r = TRotation.r270);
end;


// Draw with AlphaBlend:
class procedure TCacheBitmap.DrawTransparent(hDst: HDC; const Bitmap: TWICImage.IBitmap; const Pos: TPoint; const PixelSize: TSize; Opacity: byte);
var
  BF: TBlendFunction;
  DC: HDC;
begin
  Assert((PixelSize.cx = int32(Bitmap.Width)) and (PixelSize.cy = int32(Bitmap.Height)));

  BF.BlendOp := AC_SRC_OVER;
  BF.BlendFlags := 0;
  BF.SourceConstantAlpha := Opacity;
  BF.AlphaFormat := AC_SRC_ALPHA;

  DC := Bitmap.AcquireDC(hDst);
  try

    // AlphaBlend only handles alpha in the source pixels, but ignores alpha in the destination bitmap/device context
    GdiCheck(Windows.AlphaBlend(
      hDst,
      Pos.X, Pos.Y, PixelSize.cx, PixelSize.cy,	// logical units of hDst (set to Pixels by _UsePixelInDC)
      DC,
      0, 0, PixelSize.cx, PixelSize.cy,			// logical units of DC
      BF
    ));

  finally
    Bitmap.ReleaseDC(DC);
  end;
end;


// Draw with SetDIBitsToDevice:
class procedure TCacheBitmap.DrawOpaque(hDst: HDC; const Bitmap: TWICImage.IBitmap; const Pos: TPoint; const PixelSize: TSize);
var
  Header: TBitmapInfoHeader;
  Pixels: pointer;
begin
  Assert(Windows.GetDeviceCaps(hDst, RASTERCAPS) and RC_DIBTODEV <> 0);
  Assert((PixelSize.cx = int32(Bitmap.Width)) and (PixelSize.cy = int32(Bitmap.Height)));

  Pixels := Bitmap.GetData(Header);

  Assert((PixelSize.cx = Header.biWidth) and (PixelSize.cy = -Header.biHeight));

  // SetDIBitsToDevice() copies pixels from the DIB to the device, without transformation or stretching.
  // Only DestX + DestY are in logicl units, all other parameters are in pixels.
  // https://www-user.tu-chemnitz.de/~heha/hs/chm/petzold.chm/petzoldi/ch15c.htm
  GdiCheck(Windows.SetDIBitsToDevice(
    hDst,					// handle of destination device context
    Pos.x,					// x-coordinate of upper-left corner of dest. rect., in logical units of hDst
    Pos.y,					// y-coordinate of upper-left corner of dest. rect., in logical units of hDst
    PixelSize.cx,			// width of destination rectangle, in pixels
    PixelSize.cy,			// height of destination rectangle, in pixels
    0,						// x-coordinate of upper-left corner of the DIB, regardless of top-down/bottom-up
    0,						// y-coordinate of upper-left corner of the DIB, regardless of top-down/bottom-up
    0,						// starting scan line in the image
    PixelSize.cy,			// number of DIB scan lines contained in the buffer
    Pixels,					// pointer to the color data stored as an array of bytes
    PBitmapInfo(@Header)^,	// pointer to a BITMAPINFO structure that contains information about the DIB
    DIB_RGB_COLORS
  ) <> 0);
end;


// Draw with MaskBlt:
// The Microsoft PostScript driver does not produce anything with TransparentBlt or MaskBlt, without signalling an error.
// PostScript does not support transparency in images (PDF does), but as the driver could at least store an opaque
// image in the PS file, this is clearly a bug.
class procedure TCacheBitmap.DrawMasked(hDst: HDC; const Bitmap: TWICImage.IBitmap; const Pos: TPoint; const PixelSize: TSize);
const
  DstCopy = $00AA0029;
var
  DC: HDC;
begin
  Assert(Windows.GetDeviceCaps(hDst, RASTERCAPS) and RC_BITBLT <> 0);
  Assert((PixelSize.cx = int32(Bitmap.Width)) and (PixelSize.cy = int32(Bitmap.Height)));
  Assert(Bitmap.MaskHandle <> 0);

  DC := Bitmap.AcquireDC(hDst);
  try

    GdiCheck(Windows.MaskBlt(
      hDst,
      Pos.X, Pos.Y, PixelSize.cx, PixelSize.cy,	// logical units of hDst (set to Pixels by _UsePixelInDC)
      DC,
      0, 0,
      Bitmap.MaskHandle,
      0, 0,
      Windows.MakeRop4(DstCopy, SrcCopy)		// mask bit=1 => foreground operation, mask bit=0 => background operation
      //Windows.MakeRop4(DstCopy, BLACKNESS)	// show the mask
    ));

  finally
    Bitmap.ReleaseDC(DC);
  end;
end;


// This method expects <RequireBitmap> to do the complete transformation defined at the DC (rotation, scaling, translation),
// so the printer driver doesn't have to do it itself. The produced bitmap is then drawn onto <hDst> as an 1:1 pixel copy
// via AlphaBlend(), SetDIBitsToDevice() or MaskBlt(), respectively.
// The bitmap produced by <RequireBitmap> is reused if possible.
// It is limited to 0°, 90°, 180° and 270° DC rotations.
//
// For opaque images, this implements StretchBlt() by using SetDIBitsToDevice(), to work around at bug in at least the
// Zebra ZDesigner printer driver: It offsets the rendered image by one pixel, cropping the image at the top and printing
// a dark line below the image when the DC contains a 90° or a 270° rotation (set by SetWorldTransform), and a white line
// for 0° and 180° respectively.
class procedure TCacheBitmap.Draw(hDst: HDC; const Rect: TRect; Opacity: byte; ImageHasAlpha: boolean; Rotation: TRotation; RequireBitmap: TRequireBitmap);

  // display drivers and compatible bitmap => always, printer drivers => only when GetDeviceCaps() signals this:
  function _CanUseAlphaBlend(hDst: HDC): boolean;
  const
    CapsNeeded = SB_CONST_ALPHA or SB_PIXEL_ALPHA or SB_PREMULT_ALPHA;
  begin
    Result := (Windows.GetDeviceCaps(hDst, Windows.TECHNOLOGY) = DT_RASDISPLAY)
     or (Windows.GetObjectType(hDst) = OBJ_MEMDC)
     or (Windows.GetDeviceCaps(hDst, SHADEBLENDCAPS) and CapsNeeded = CapsNeeded);
  end;

  // Revert all DC properties.
  procedure _RestoreDC(DC: HDC; Savepoint: integer);
  begin
    GdiCheck( Windows.RestoreDC(DC, Savepoint) );
  end;

  // Resets the logical units of the DC to MM_TEXT and no transformation, and returns a savepoint cookie.
  function _UsePixelInDC(DC: HDC): integer;
  begin
    Result := Windows.SaveDC(DC);
    GdiCheck(Result <> 0);
    try
      // reset the world transformation:
      // https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-modifyworldtransform
      if Windows.GetGraphicsMode(DC) = GM_ADVANCED then
        GdiCheck( Windows.ModifyWorldTransform(DC, PXForm(nil)^, MWT_IDENTITY) );
      // this also resets viewport origin and window origin:
      GdiCheck( Windows.SetMapMode(DC, MM_TEXT) <> 0);
      Windows.SetViewportOrgEx(DC, 0, 0, nil);
      Windows.SetWindowOrgEx(DC, 0, 0, nil)
    except
      _RestoreDC(DC, Result);
      raise;
    end;
  end;

var
  PixelRect: TRect;
  PixelSize: TSize;
  Rot: TRotation;
  Savepoint: integer;
  Bitmap: TWICImage.IBitmap;
  BitmapFmt: TBitmapFmt;
begin
  // convert Rect from logical units to pixel coordinates at the raw device surface of hDst
  // (this takes into account: global transformation, map mode, viewport offset, window offset)
  PixelRect := Rect;
  Windows.LPtoDP(hDst, PixelRect, 2);

  // determine image size and rotation:
  PixelSize.cx := PixelRect.Right - PixelRect.Left;
  PixelSize.cy := PixelRect.Bottom - PixelRect.Top;

  // could happen through Canvas.StretchDraw, and will cause CreateDIBSection to fail:
  if (PixelSize.cx = 0) or ((PixelSize.cy = 0)) then
    exit;

  if PixelSize.cx < 0 then
    if PixelSize.cy < 0 then Rot := TRotation.r180
    else Rot := TRotation.r90
  else
    if PixelSize.cy < 0 then Rot := TRotation.r270
    else Rot := TRotation.r0;

  Rot := TCacheBitmap.AddRotation(Rot, Rotation);

  // the orientation in MM_TEXT is upper-left to bottom-right:
  if PixelSize.cx < 0 then begin PixelRect.Left := PixelRect.Right; PixelSize.cx := -PixelSize.cx; end;
  if PixelSize.cy < 0 then begin PixelRect.Top := PixelRect.Bottom; PixelSize.cy := -PixelSize.cy; end;

  {$ifdef UseMaskBltForTransparentImages}

  if not ImageHasAlpha and (Opacity = 255) then
    // opaque rendering with BGR pixels:
    BitmapFmt := bfOpaque
  else if _CanUseAlphaBlend(hDst) then
    // use transparent rendering with PBGRA pixels:
    BitmapFmt := bfPremultBGRA
  else
    // use MaskBlt with BGR pixels (rendered on a white background):
    BitmapFmt := bfOpaqueWithMask;

  {$else}

  if (ImageHasAlpha or (Opacity <> 255)) and _CanUseAlphaBlend(hDst) then
    // use transparent rendering with PBGRA pixels:
    BitmapFmt := bfPremultBGRA
  else
    // opaque rendering with BGR pixels:
    BitmapFmt := bfOpaque;

  {$endif};

  // Provide a scaled and rotated bitmap:
  Bitmap := RequireBitmap(PixelSize.cx, PixelSize.cy, Rot, BitmapFmt);

  Savepoint := _UsePixelInDC(hDst);
  try

    case BitmapFmt of
    bfOpaque:
      // image has no transparency:
      TCacheBitmap.DrawOpaque(hDst, Bitmap, PixelRect.TopLeft, PixelSize);

    bfOpaqueWithMask:
      // image has transparency but hDst does not support AlphaBlend => use MaskBlt (image was rendered over a solid white background)
      TCacheBitmap.DrawMasked(hDst, Bitmap, PixelRect.TopLeft, PixelSize);

    bfPremultBGRA:
      // image has transparency and hDst does support AlphaBlend:
      TCacheBitmap.DrawTransparent(hDst, Bitmap, PixelRect.TopLeft, PixelSize, Opacity);

    end;

  finally
    _RestoreDC(hDst, Savepoint);
  end;
end;


// See:
// "A survey of the various ways of creating GDI bitmaps with predefined data": https://devblogs.microsoft.com/oldnewthing/?p=95875
//  https://github.com/microsoft/Windows-classic-samples/blob/main/Samples/Win7Samples/multimedia/wic/wicviewergdi/WicViewerGdi.cpp
//  DemoApp::CreateDIBSectionFromBitmapSource()
constructor TCacheBitmap.Create(Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt);
begin
  inherited Create;

  // otherwise, CreateDIBSection fails:
  Assert((Width > 0) and (Height > 0));

  FRotation := Rotation;
  FBitmapFmt := BitmapFmt;

  FHeader.biSize := sizeof(FHeader);
  FHeader.biWidth := Width;
  FHeader.biHeight := -integer(Height);	// Direct2D needs a top-down DIB
  FHeader.biPlanes := 1;
  FHeader.biBitCount := FPixelBytes * 8;
  FHeader.biCompression := BI_RGB;
  FHeader.biSizeImage := Width * Height * FPixelBytes;

  // allocate memory for the pixels in a portion of the pagefile (regular memory, outside of any heap, zero-initialized):

  FMemMapHandle := Windows.CreateFileMapping(INVALID_HANDLE_VALUE, nil, PAGE_READWRITE or SEC_COMMIT, 0, FHeader.biSizeImage, nil);
  Win32Check(FMemMapHandle <> 0);

  FPixels := Windows.MapViewOfFile(FMemMapHandle, FILE_MAP_ALL_ACCESS, 0, 0, 0);
  Win32Check(FPixels <> nil);
end;


destructor TCacheBitmap.Destroy;
begin
  if FPixels <> nil then Win32Check(Windows.UnmapViewOfFile(FPixels));
  if FMemMapHandle <> 0 then Win32Check(Windows.CloseHandle(FMemMapHandle));
  if FMaskHandle <> 0 then GdiCheck(Windows.DeleteObject(FMaskHandle));
  inherited;
end;


// Creates a memory buffer and then renders <Src> into it. The image is strechted in both dimensions independently to
// fit the bitmap into <Width, Height>.
// For HasAlpha=true and BitmapFmt = TBitmapFmt.bfOpaque, the resulting bitmap is blended with a white background to
// properly remove the transparency.
constructor TCacheBitmap.CreateFromWIC(const Src: IWICBitmap; HasAlpha: boolean; Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt);
var
  Rotator: IWICBitmapFlipRotator;
  Scaler: IWICBitmapScaler;
  Converter: IMyFormatConverter;
begin
  Assert(Assigned(Src));

  self.Create(Width, Height, Rotation, BitmapFmt);

  WicCheck(TWICImage.ImagingFactory.CreateBitmapFlipRotator(Rotator));
  WicCheck(TWICImage.ImagingFactory.CreateBitmapScaler(Scaler));
  Converter := TMyFormatConverter.Create;

  // Src being a IWICBitmap (and not a IWICBitmapSource) speeds up the rotation by 90° and 270° by IWICBitmapFlipRotator drastically:
  // https://learn.microsoft.com/en-us/windows/win32/api/wincodec/nn-wincodec-iwicbitmapfliprotator

  // Setup a render pipeline:
  // (1) rotate (Src being a IWICBitmap allows the rotator to use Lock to access all pixels)
  // (2) scale (down-scale might perform anti-aliasing)
  // (3) convert to the final pixel format, with special handling of alpha channel removal
  WicCheck(Rotator.Initialize(Src, TWICBitmapTransformOptions(FRotation)));
  WicCheck(Scaler.Initialize(Rotator, Width, Height, WICBitmapInterpolationModeHighQualityCubic));
  WicCheck(Converter.Initialize(Scaler, HasAlpha, BitmapFmt));

  // rendering to FPixels:
  WicCheck(Converter.CopyPixels(nil, FHeader.biWidth * FPixelBytes, FHeader.biSizeImage, FPixels));

  {$ifdef UseMaskBltForTransparentImages}
  if FBitmapFmt = bfOpaqueWithMask then self.CreateMask;
  {$endif}
end;


// Creates a memory buffer and then renders <Src> into it. The image is strechted in both dimensions independently to
// fit the bitmap into <Width, Height>.
constructor TCacheBitmap.CreateFromSVG(const Src: ISVG; Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt);
var
  Background: TColor;
  AlphaFormat: TAlphaFormat;
begin
  Assert(Assigned(Src));

  self.Create(Width, Height, Rotation, BitmapFmt);

  case FBitmapFmt of
  bfOpaque:       begin AlphaFormat := afIgnored;       Background := clWhite; end;
  bfStraightBGRA: begin AlphaFormat := afDefined;       Background := clNone; end;
  else            begin AlphaFormat := afPremultiplied; Background := clNone; end;
  end;

  // overwrites everything in FPixels:
  Src.GetPixels(FHeader, FPixels, AlphaFormat, FRotation, Background);

  {$ifdef UseMaskBltForTransparentImages}
  if FBitmapFmt = bfOpaqueWithMask then self.CreateMask;
  {$endif}
end;


{$ifdef UseMaskBltForTransparentImages}

// Saturated addition for each channel is needed, as channel values could be one too large due to rounding in Direct2D/WIC.
class procedure TCacheBitmap.AddWhite(Pix: PRGBQuad; White: byte);
asm
  // 32bit: EAX = Pix, DL = White  (first 3 integer parameters: EAX, EDX, ECX)
  // 64bit: RCX = Pix, DL = White  (first 4 parameters: RCX, RDX, R8, R9 / XMM0..XMM3; RAX+R10+R11+XMM4+XMM5 can be freely used)

  {$if sizeof(pointer) = 8}
  MOVD XMM4, [RCX]
  {$else}
  MOVD XMM4, [EAX]
  {$ifend}
  MOVZX EDX, DL				// fill lower 3 byte of XMM5 with <White>
  MOV DH, DL
  SHL EDX, 8
  MOV DL, DH
  MOVD XMM5, EDX
  PADDUSB XMM4, XMM5		// saturated addition per byte (SSE2), does not change alpha
  {$if sizeof(pointer) = 8}
  MOVD [RCX], XMM4
  {$else}
  MOVD [EAX], XMM4
  {$ifend}
end;


// Returns the value with the bytes in reverse order.
class function TCacheBitmap.ReverseBytes(v: uint32): uint32;
asm
  {$if sizeof(pointer) = 8}
  MOV EAX, ECX
  {$ifend}
  BSWAP EAX
end;


// Expects a premultiplied bitmap in <FBitmap>.
// Create a monochrome DIB of the same size as <FBitmap>, containing 0 (black) for opaque pixels, and 1 for transparent
// pixels. Only pixels with alpha = 0 will be treated as transparent, all others as opaque.
procedure TCacheBitmap.CreateMask;
var
  Header: TBitmapInfoHeader;
  MonoPixels: ^uint32;
  Pixels: PRGBQuad;
  row, col: integer;
  MonoPix32: uint32;
  Shift: uint32;
begin
  Assert(FBitmapFmt = bfOpaqueWithMask);

  // create monochrome DIB:

  Header := FHeader;
  Header.biBitCount := 1;
  Header.biSizeImage := 0;

  FMaskHandle := Windows.CreateDIBSection(0, PBitmapInfo(@Header)^, DIB_RGB_COLORS, pointer(MonoPixels), 0, 0);
  Win32Check(FMaskHandle <> 0);

  // Loop through the pixels to fill the mask bitmap and to mix with white as background color, so it looks correct
  // on paper. Therefore, the pixels are no longer premultiplied, but opaque.

  Pixels := FPixels;

  for row := 0 to -FHeader.biHeight - 1 do begin
    MonoPix32 := 0;
    Shift := $80000000;
    for col := 0 to FHeader.biWidth - 1 do begin
      // Alpha = 0 => 100% transparent pixel => exclude from output by mask
      // Alpha = 1..254 => partially transparent pixel => add white background to make it opaque
      // Alpha = 255 => opaque pixel => nothing to do
      if Pixels.rgbReserved = 0 then
        MonoPix32 := MonoPix32 or Shift
      else if Pixels.rgbReserved < 255 then
        self.AddWhite(Pixels, not Pixels.rgbReserved);

      inc(Pixels);
      Shift := Shift shr 1;

      if Shift = 0 then begin
        MonoPixels^ := self.ReverseBytes(MonoPix32);
        inc(MonoPixels);
        MonoPix32 := 0;
        Shift := $80000000;
      end;
    end;
    if Shift <> $80000000 then begin
      // a stride is a multiple of DWORDs => we can always store the incomplete DWORD, and this adjusts the pointer
      // to the next stride:
      MonoPixels^ := self.ReverseBytes(MonoPix32);
      inc(MonoPixels);
    end;
  end;

  Windows.GdiFlush;
end;

{$endif}


// Returns an device context with the cached bitmap selected into. Must be followed with a call to ReleaseDC().
// "What are the dire consequences of not selecting objects out of my DC?": https://devblogs.microsoft.com/oldnewthing/20130306-00/?p=5043
// "A survey of the various ways of creating GDI bitmaps with predefined data": https://devblogs.microsoft.com/oldnewthing/?p=95875
function TCacheBitmap.AcquireDC(hDst: HDC): HDC;
var
  BM: HBITMAP;
  Dummy: pointer;
begin
  Result := Windows.CreateCompatibleDC(hDst);
  GdiCheck(Result <> 0);
  try
    // create a GDI bitmap from the content of the FMemMapHandle memory:
    // This maps the FMemMapHandle memory block a second time into memory and therefore returns a different value in Dummy
    // than we already have in FPixels!
    BM := Windows.CreateDIBSection(0, PBitmapInfo(@FHeader)^, DIB_RGB_COLORS, Dummy, FMemMapHandle, 0);
    Win32Check(BM <> 0);
    try
      GdiCheck(Windows.SelectObject(Result, BM) <> 0);
    except
      Windows.DeleteObject(BM);
      raise;
    end;
  except
    self.ReleaseDC(Result);
    raise;
  end;
end;


// Deletes the device context and its current bitmap. Must only be called when AcquireDC was succesful.
procedure TCacheBitmap.ReleaseDC(DC: HDC);
var
  BM: HBITMAP;
begin
  Assert(DC <> 0);
  BM := Windows.GetCurrentObject(DC, OBJ_BITMAP);
  // first delete DC, to unreference the bitmap:
  GdiCheck(Windows.DeleteDC(DC));
  // then delete the bitmap (freeing up the MapViewOfFile created by CreateDIBSection):
  GdiCheck(Windows.DeleteObject(BM));
end;


function TCacheBitmap.MaskHandle: HBITMAP;
begin
  Result := FMaskHandle;
end;


function TCacheBitmap.GetData(out Header: TBitmapInfoHeader): pointer;
begin
  Header := FHeader;
  Result := FPixels;
end;


function TCacheBitmap.Rotation: TRotation;
begin
  Result := FRotation
end;

function TCacheBitmap.BitmapFmt: TBitmapFmt;
begin
  Result := FBitmapFmt;
end;


function TCacheBitmap.Width: uint32;
begin
  Result := FHeader.biWidth;
end;


function TCacheBitmap.Height: uint32;
begin
  Result := -FHeader.biHeight;
end;


// Due to the handling of AlphaFormat in TBitmap, there is no way to store an image with transparency in a TBitmap
// which works for both, drawing to a canvas vs. saving to a stream. Copying to the clipboard is also affected,
// see comments at method TWicImage.SaveToClipboardFormat.
//
// * TBitmap.SaveToStream is buggy:
//   - For afIgnore, the bitmap is saved "as is" (correct).
//   - For afDefined, TBitmap.UnPreMultiplyAlpha is called, which is just wrong for already straight RGB and it
//     makes 100% transparent pixels black (UnPreMultiplyAlpha must only be called when the bitmap is afPremultiplied).
//   - For afPremultiplied, the bitmap is saved "as is" (bug: should be saved with straight RGB).
//
//   To preserve transparency, the DIBV5 bitmap header must be used. Also, the bitmap must be saved with straight RGB,
//   as Windows / WIC expect and produce this.
//   If the goal is to save without transparency, then in both cases (afDefined + afPremultiplied) the bitmap must be
//   rendered on a defined opaque background (preferrable with a selectable color), to support paper and light vs. dark
//   GUI theming. The resulting opaque image to be saved would have straight RGB.
//
// * When drawing a TBitmap to a canvas, the VCL would need to use different drawing primitives depending on the support
//   of AlphaBlend() by the destination device. But it always uses AlphaBlend when the specific content has transparency
//   (Transparent = false and SupportsPartialTransparency = true) which works on screen DCs and memory DCs, but fails on
//   printer DCs.
procedure TCacheBitmap.AssignTo(Dest: TBitmap);
var
  PixelSize: TSize;
  dib: DIBSECTION;
  i: integer;
  Src, Dst: PByte;
  RowSize: integer;
begin
  PixelSize.cx := self.Width;
  PixelSize.cy := self.Height;

  Dest.Handle := 0;
  Dest.PixelFormat := pf32bit;
  case FBitmapFmt of
  bfStraightBGRA: Dest.AlphaFormat := afDefined;
  bfPremultBGRA:  Dest.AlphaFormat := afPremultiplied;
  else            Dest.AlphaFormat := afIgnored;
  end;
  Dest.SetSize(PixelSize.cx, PixelSize.cy);

  Assert(Dest.HandleType = bmDIB);

  // get pointer to the DIB pixel buffer inside <Dest>:
  GdiCheck(Windows.GetObject(Dest.Handle, sizeof(dib), @dib) = sizeof(dib));

  Assert(dib.dsBmih.biSizeImage = FHeader.biSizeImage);
  Assert(dib.dsBmih.biWidth = PixelSize.cx);
  Assert(dib.dsBmih.biHeight = PixelSize.cy);
  Assert(dib.dsBmih.biBitCount = 8 * FPixelBytes);

  // copy pixel rows & convert from top-down to bottom-up (as dib.dsBmih.biHeight is positive):
  Src := FPixels;
  Dst := PByte(dib.dsBm.bmBits) + FHeader.biSizeImage;
  RowSize := PixelSize.cx * FPixelBytes;
  for i := 0 to PixelSize.cy - 1 do begin
    dec(Dst, RowSize);
    System.Move(Src^, Dst^, RowSize);
    inc(Src, RowSize);
  end;

  Windows.GDIFlush;
end;


{ TWICImage }

// class constructors are executed in the main thread.
class constructor TWICImage.Create;
begin
  if (FComInMainThread = cimUnknown) and (Windows.GetCurrentThreadId = System.MainThreadID) then begin
    // *** This is a band-aid for the case that the main thread did not initialize COM, or has no chance to do it
    // before TApplication.Create is executed by the init section of the "Controls" unit. One such case is a console
    // application which uses units wich depend on VCL units (like "Printers" or "Clipbrd").
    //
    // We need to keep COM initialized as long as FImagingFactory is assigned. For the main thread, this timeframe needs
    // to be independent from TApplication.Create/Destroy (which call OleInitialize and OleUninitialize), as
    // OleUninitialize will unload WindowsCodecs.dll if no other COM initialization is active for the thread.
    // The CoInitialize call must be compatible with OleInitialize, otherwise it will fail when TApplication.Create was
    // already called.
    // Threads other than the main thread need to do their own COM initialization and shutdown, with the desired
    // apartment type.
    // https://devblogs.microsoft.com/oldnewthing/20130419-00/?p=4613

    if ActiveX.Succeeded(ActiveX.CoInitialize(nil)) then FComInMainThread := cimNeedUninit else FComInMainThread := cimChecked;
  end;

  // always called by the main thread, before the application can/should create any thread:
  WicCheck( ActiveX.CoCreateInstance(CLSID_WICImagingFactory, nil, CLSCTX_INPROC_SERVER, IWICImagingFactory, FImagingFactory) );
end;


// class destructors are executed in the main thread. The app must make sure that no other thread is still runnning at
// this point.
class destructor TWICImage.Destroy;
begin
  FImagingFactory := nil;
  if FComInMainThread = cimNeedUninit then ActiveX.CoUninitialize;
end;


// Workaround for programs like MS Office 365 or LibreOffice which ignore the alpha channel in DIBV5 BGRA images when
// reading from clipboard.
//
// Sets each [100% transparent] pixel to [100% transparent white]. As the pixel is still 100% transparent, it makes no
// difference for apps which respect the alpha channel; but is "more correct" for apps which ignores alpha in bitmaps.
//
// NOTE: While this makes an image with transparency somewhat usable for such misbehaving programs, all partially
// transparent pixels will still be displayed in a wrong way (these pixels should be mixed with the current background
// of the app's document).
class procedure TWICImage.MakeTransparentPixelsWhite(Pixels: PRGBQUAD; Count: uint32);
begin
  while Count > 0 do begin
    dec(Count);
    if Pixels[Count].rgbReserved = 0 then DWORD(Pixels[Count]) := $00FFFFFF;
  end;
end;


class procedure TWICImage.MakeTransparentPixelsWhite(Header: PBitmapV5Header; Size: uint32);
const
  DIBV5_GAP = 3 * sizeof(DWORD);
  PIXEL_OFFFSET = sizeof(BITMAPV5HEADER) + DIBV5_GAP;
  // Due to unclear documentation, this non-needed gap is used by most programs for DIBV5 data, including WIC itself,
  // and advertized a lot at stackoverflow.com. It is also present in the clipboard data CF_DIBV5 when making a screenshot
  // in Windows (Alt+PrtScrn).
  // This is wrong, as https://learn.microsoft.com/en-us/windows/win32/api/wingdi/ns-wingdi-bitmapinfoheader in regards
  // to BI_BITFIELDS only applies to *BITMAPINFOHEADER*, while https://learn.microsoft.com/en-us/windows/win32/api/wingdi/ns-wingdi-bitmapv5header
  // states that BI_BITFIELDS in a *BITMAPV5HEADER* refers to the added fields bV5RedMask + bV5GreenMask + bV5BlueMask
  // (but bV5AlphaMask is not mentioned, why?).
begin
  Assert(Header.bv5Height > 0);
  Assert((Size = PIXEL_OFFFSET + uint32(Header.bV5Width * Header.bv5Height) * sizeof(RGBQUAD)) and (Header.bv5Compression = BI_BITFIELDS) and (Header.bv5ClrUsed = 0));
  TWICImage.MakeTransparentPixelsWhite(PRGBQUAD(PByte(Header) + PIXEL_OFFFSET), Header.bv5Width * Header.bv5Height);
end;


// Creates an object without an image.
constructor TWICImage.Create;
begin
  inherited;
  self.SetImageFormat(wifBmp);
end;


procedure TWICImage.MakeEmpty;
begin
  FWicBitmap := nil;
  FWidth := 0;
  FHeight := 0;
  FWithAlpha := false;
  FBitsPerPixel := 0;
  FRotation := TRotation.r0;
  FDPI := 0;
  FBitmap := nil;
end;


procedure TWICImage.Assign(Source: TPersistent);
var
  SrcImage: TWICImage;
  tmp: TStream;
begin
  if Source = self then exit;

  if Source is TWICImage then begin
    SrcImage := TWICImage(Source);

    // share everything with the source:
    FWicBitmap := SrcImage.FWicBitmap;
    FWidth := SrcImage.FWidth;
    FHeight := SrcImage.FHeight;
    FWithAlpha := SrcImage.FWithAlpha;
    FBitsPerPixel := SrcImage.FBitsPerPixel;
    FRotation := SrcImage.FRotation;
    FDPI := SrcImage.FDPI;
    FEncodingFormat := SrcImage.FEncodingFormat;
    FBitmap := SrcImage.FBitmap;
    self.Changed(self);
    exit;
  end;

  if Source is TBitmap then begin
    // create FWicBitmap:
    tmp := TMemoryStream.Create;
    try
      // In all versions including Delphi 13.2, TBitmap.AlphaFormat is not handled correctly:
      // (1) TBitmap.WriteStream contains:
      //      if (FImage.FDIB.dsBMIh.biBitCount = 32) and (FAlphaFormat = afDefined) then
      //        UnPreMultiplyAlpha;
      //     This should be done for afPremultiplied, not for afDefined!
      // (2) TBitmap.SetAlphaFormat is wrong, as it calls PreMultiplyAlpha/UnPreMultiplyAlpha for wrong combinations
      //     of old vs. new AlphaFormat value.
      // (3) TBitmap.SetHandle does not set FAlphaFormat at all.
      // (4) TBitmap.Draw uses AlphaBlend without forcing AlphaFormat to afPremultiplied which is required by AlphaBlend.
      // (5) TBitmap.Draw does not query the destincation DC if it even supports AlphaBlend.
      // => TBitmap is broken, could only be used with opaque bitmaps. So we just use SaveToStream + LoadFromStream.
      TBitmap(Source).SaveToStream(tmp);
      tmp.Position := 0;
      self.LoadFromStream(tmp);
    finally
      tmp.Free;
    end;
    exit;
  end;

  // maybe Source.AssignTo could handle this:
  inherited;
end;


procedure TWICImage.AssignTo(Dest: TPersistent);
begin
  Assert(Dest <> self);

  if self.Empty then begin
    Dest.Assign(nil);
    exit;
  end;

  if Dest is TBitmap then begin
    // For drawing on screen, premultiplied alpha is preferrable (expected by TransparentBlt).
    // For saving into a file or to the clipboard, straight alpha must be used.
    if FWithAlpha then
      self.RequireBitmap(FWidth, FHeight, FRotation, bfPremultBGRA)
    else
      self.RequireBitmap(FWidth, FHeight, FRotation, bfOpaque);
    FBitmap.AssignTo(TBitmap(Dest));
    exit;
  end;

  inherited;
end;


// Property Rotation: Controls drawing and behavior of SaveToStream/SaveToFile/SaveToClipboardFormat/Assign.
procedure TWICImage.SetRotation(Value: TRotation);
begin
  if FRotation = Value then exit;

  if TCacheBitmap.IsOddRotation(Value) <> TCacheBitmap.IsOddRotation(FRotation) then
    SwapUInt32(FWidth, FHeight);

  FRotation := Value;
end;


// Overrides TGraphic.Draw.
//
// Draws the image into <Canvas> strechted to <Rect> with the current opacity (Property Opacity).
procedure TWICImage.Draw(Canvas: TCanvas; const Rect: TRect);
begin
  self.DrawTransparent(Canvas, Rect, 255);
end;


// Overrides TGraphic.DrawTransparent.
//
// Canvas: Destination of the rendering.
// Rect: Positon and size to draw the image to <Canvas>, in the Logical Units as currently set in <Canvas>.
// Opacity: Adds overall transparency to the drawn image (0 = fully transparent, 255 = draw original colors,
//   in-between = make everything transparent).
procedure TWICImage.DrawTransparent(Canvas: TCanvas; const Rect: TRect; Opacity: byte);
begin
  if not self.Empty then
    TCacheBitmap.Draw(Canvas.Handle, Rect, Opacity, FWithAlpha, FRotation, self.RequireBitmap);
end;


// Property Empty: Returns true if no image is loaded into this object.
function TWICImage.GetEmpty: boolean;
begin
  Result := not Assigned(FWicBitmap);
end;


function TWICImage.GetHandle: IWicBitmapSource;
begin
  Result := FWicBitmap;
end;


function TWICImage.GetHeight: integer;
begin
  Result := FHeight;
end;


function TWICImage.GetWidth: integer;
begin
  Result := FWidth;
end;


procedure TWICImage.SetHeight(Value: integer);
begin
  raise EInvalidGraphicOperation.Create(Consts.SChangeWicSize);
end;


procedure TWICImage.SetWidth(Value: integer);
begin
  raise EInvalidGraphicOperation.Create(Consts.SChangeWicSize);
end;


// Property SupportsPartialTransparency: Returns true if the image format allows for transparency.
function TWICImage.GetSupportsPartialTransparency: boolean;
begin
  Result := FWithAlpha;
end;


// Helper for LoadFromMemory and LoadFromStream.
procedure TWICImage.GetImageProps;
var
  Fmt: TGUID;
  PixelInfo: IWICComponentInfo;
  Info: IWICPixelFormatInfo2;
  WithAlpha: BOOL;
  BitsPerPixel: uint32;
  Dummy: double;
begin
  WicCheck(FWicBitmap.GetPixelFormat(Fmt));
  WicCheck(FImagingFactory.CreateComponentInfo(Fmt, PixelInfo));
  Info := PixelInfo as IWICPixelFormatInfo2;

  // get FWithAlpha:
  WicCheck(Info.SupportsTransparency(WithAlpha));
  FWithAlpha := WithAlpha;

  // get FBitsPerPixel:
  WicCheck(Info.GetBitsPerPixel(BitsPerPixel));
  FBitsPerPixel := BitsPerPixel;

  // get FWidth + FHeight:
  WicCheck(FWicBitmap.GetSize(FWidth, FHeight));

  // get FDPI:
  WicCheck(FWicBitmap.GetResolution(FDPI, Dummy));
end;


// Reads from the current stream position. If sucessfull, sets everything except FBitmap from the content.
// For BMP images, the stream may optionally include a BITMAPFILEHEADER (file data will have it, clipboard data will not).
// "Starting with Windows 8, 32-bit Windows BMP files written using the BITMAPV5HEADER with valid alpha channel content
// are read as WICPixelFormat32bppBGRA."
procedure TWICImage.LoadFromStream(Stream: TStream);

  function _IsNotPremultiplied: boolean;
  var
    Fmt: TGUID;
  begin
    WicCheck(FWicBitmap.GetPixelFormat(Fmt));

    Result := (Fmt <> GUID_WICPixelFormat32bppPBGRA)
     and (Fmt <> GUID_WICPixelFormat32bppPRGBA)
     and (Fmt <> GUID_WICPixelFormat64bppPRGBA)
     and (Fmt <> GUID_WICPixelFormat64bppPBGRA)
     and (Fmt <> GUID_WICPixelFormat128bppPRGBAFloat)
     and (Fmt <> GUID_WICPixelFormat64bppPRGBAHalf);
  end;

var
  Decoder: IWICBitmapDecoder;
  Frame: IWICBitmapFrameDecode;
begin
  try
    self.MakeEmpty;

    Assert(not Assigned(FWicBitmap));

    try
      WicCheck(FImagingFactory.CreateDecoderFromStream(TStreamAdapter.Create(Stream), nil, WICDecodeMetadataCacheOnDemand, Decoder));
      WicCheck(Decoder.GetContainerFormat(FEncodingFormat));
      WicCheck(Decoder.GetFrame(0, Frame));
      WicCheck(FImagingFactory.CreateBitmapFromSource(Frame, WICBitmapCacheOnLoad, FWicBitmap));

      self.GetImageProps;

      // test that BMP files are always read as "not premultiplied". If so, we need to save them also as "not premultiplied":
      Assert((self.ImageFormat <> wifBmp) or _IsNotPremultiplied);
    except
      self.MakeEmpty;
      raise;
    end;

  finally
    self.Changed(self);
  end;
end;


// Writes the image as .ImageFormat into the stream, applying the current value of the Rotation property.
// The write starts at the current stream position. When Empty is true, nothing is written (like TBitmap).
//
// The pixel format is not set explicitly, except that BMP images *with* transparency is written as "DIBV5" using
// 32bpp BGRA pixels (not premultiplied). For all other BMP images, WIC uses the standard bitmap header which
// does not support transparency.
//
// DIBV5 *files* with transparency are read correctly by most applications, including Paint.exe and MS Office 365
// apps. But DIBV5 in the clipboard is mishandled by most applications.
//
// Note: https://learn.microsoft.com/en-us/windows/win32/wic/bmp-format-overview implies that BMP files with alpha/DIBV5
// should not use "premultiplied alpha", as WICPixelFormat32bppBGRA is documented as the pixel format to be used with
// 'EnableV5Header32bppBGRA'. Also, WIC always loads BMPs as "not premultiplied", so we write them the same.
procedure TWICImage.SaveToStream(Stream: TStream);

  procedure _SetBmpWithAlpha(const Bag: IPropertyBag2);
  var
    Prop: TPROPBAG2;
    PropValue: Variant;
  begin
    // https://learn.microsoft.com/en-us/windows/win32/wic/bmp-format-overview
    Windows.ZeroMemory(@Prop, sizeof(Prop));
    Prop.pstrName := 'EnableV5Header32bppBGRA';
    PropValue := true;
    WicCheck(Bag.Write(1, @Prop, @PropValue));
  end;

type
  PIPropertyBag2 = ^IPropertyBag2;
var
  Rotator: IWICBitmapFlipRotator;
  Encoder: IWICBitmapEncoder;
  Frame: IWICBitmapFrameEncode;
  Bag: IPropertyBag2;
  PixFmt: TGUID;
  UseDIBV5: boolean;
begin
  if self.Empty then exit;

  WicCheck(FImagingFactory.CreateEncoder(FEncodingFormat, nil, Encoder));

  WicCheck(Encoder.Initialize(TStreamAdapter.Create(Stream), WICBitmapEncoderNoCache));
  WicCheck(Encoder.CreateNewFrame(Frame, Bag));

  UseDIBV5 := FWithAlpha and (self.ImageFormat = wifBmp);

  if UseDIBV5 then
    _SetBmpWithAlpha(Bag);

  WicCheck(Frame.Initialize(Bag));

  if UseDIBV5 then begin
    // EnableV5Header32bppBGRA (BITMAPV5HEADER) works only with BGRA, but not with PBGRA => enforce this:
    PixFmt := GUID_WICPixelFormat32bppBGRA;
    WicCheck(Frame.SetPixelFormat(PixFmt));
    // Otherwise, BITMAPINFOHEADER is used by WIC which dont support transparency, so we expect straight RGB to be written.
  end;

  WicCheck(TWICImage.ImagingFactory.CreateBitmapFlipRotator(Rotator));
  WicCheck(Rotator.Initialize(FWicBitmap, TWICBitmapTransformOptions(FRotation)));

  WicCheck(Frame.WriteSource(Rotator, nil));
  WicCheck(Frame.Commit);

  WicCheck(Encoder.Commit);
end;


// This is called by TPicture.LoadFromClipboard, for formats registered with TPicture.RegisterClipboardFormat for this
// TGraphics descendant (TWICImage), but it could also be called directly from application code with some arbitrary
// <AFormat> value.
// https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats
// https://stackoverflow.com/questions/37901425/get-32-bit-rgba-image-from-windows-clipboard
procedure TWICImage.LoadFromClipboardFormat(AFormat: Word; AData: THandle; APalette: HPALETTE);
var
  Mem: TStream;
  Ptr: pointer;
begin
  // GlobalLock will fail if AData is not a HGLOBAL or is zero:
  Ptr := Windows.GlobalLock(AData);
  if Ptr = nil then exit;
  try
    Mem := TMemoryStream.Create;
    try
      Mem.Write(Ptr^, Windows.GlobalSize(AData));
      Mem.Position := 0;
      self.LoadFromStream(Mem);
    finally
      Mem.Free;
    end;
  finally
    Windows.GlobalUnlock(AData)
  end;
end;


// Assigns a HGLOBAL handle to <AData>, and a predefined or registered clipboard format identifier to <AFormat>.
// This is independent from TPicture.RegisterClipboardFormat.
//
// Puts the image as .ImageFormat into the <AData> memory block, applying the current value of the Rotation property.
//
// For ImageFormat = wifBmp, an image with transparency is placed as CF_DIBV5 in the clipboard, using BGRA pixels (not
// premultiplied); any other wifBmp is placed as CF_DIB, using BGR pixels.
// Only *very* few windows programs read CF_DIBV5 images correctly: Paint.NET does, but all Microsoft Office 365 apps
// ignore the alpha channel, and Paint.exe throws an error. This is very strange as they import DIBV5 .bmp files
// correctly, with transparency/alpha channel.
// Due to these issues (and due to the enormous size of BMP), you should use wifPng instead of wifBmp.
procedure TWICImage.SaveToClipboardFormat(var AFormat: Word; var AData: THandle; var APalette: HPALETTE);
var
  Mem: TMemoryStream;
  Size: uint32;
  Src: PByte;
  Dst: pointer;
begin
  APalette := 0;

  case self.ImageFormat of
  wifBmp:  AFormat := CF_DIB;
  wifPng:  AFormat := Windows.RegisterClipboardFormat('PNG');	// supported by prominent apps (MS Office)
  wifJpeg: AFormat := Windows.RegisterClipboardFormat('JPG');
  wifGif:  AFormat := Windows.RegisterClipboardFormat('GIF');
  wifTiff: AFormat := CF_TIFF;	// the clipboard stores a valid TIFF file, not supported by known apps
  else     AFormat := 0; // wifWMPhoto, wifOther
  end;

  Mem := TMemoryStream.Create;
  try
    self.SaveToStream(Mem);

    Src := Mem.Memory;
    Size := Mem.Size;

    if AFormat = CF_DIB then begin
      // WIC writes a BITMAPFILEHEADER, as for a .bmp file:
      // https://learn.microsoft.com/en-us/windows/win32/gdi/bitmap-storage
      Assert((Size >= sizeof(Windows.BITMAPFILEHEADER) + sizeof(BITMAPINFOHEADER)) and (PWord(Src)^ = $4D42));

      // CF_DIB and CF_DIBV5 do not use the BITMAPFILEHEADER:
      dec(Size, sizeof(Windows.BITMAPFILEHEADER));
      inc(Src, sizeof(Windows.BITMAPFILEHEADER));

      if PBitmapInfoHeader(Src).biSize = sizeof(BITMAPV5HEADER) then begin
        // the pixel format set by SaveToStream for CF_DIBV5 is BGRA (not premultiplied)
        TWICImage.MakeTransparentPixelsWhite(PBitmapV5Header(Src), Size);
        AFormat := CF_DIBV5;
      end;
    end;

    AData := Windows.GlobalAlloc(GMEM_MOVEABLE, Size);
    Win32Check(AData <> 0);

    Dst := Windows.GlobalLock(AData);
    Move(Src^, Dst^, Size);
    Windows.GlobalUnlock(AData);

  finally
    Mem.Free;
  end;
end;


{$ifdef SIMPLE_CLIPBOARD}
// SaveToClipboard(Clip, TWICImageFormat.wifBmp, 0): suppports transparency (but very few programs use it correctly if the image does contain transparency)
// SaveToClipboard(Clip, TWICImageFormat.wifPng, Clip.RegisterFormat('PNG')): suppports transparency
// SaveToClipboard(Clip, TWICImageFormat.wifGif, Clip.RegisterFormat('GIF')): suppports transparency
// SaveToClipboard(Clip, TWICImageFormat.wifJpeg, Clip.RegisterFormat('???')): ???
// SaveToClipboard(Clip, TWICImageFormat.wifTiff, Clip.RegisterFormat('???')): ??? (not CF_TIFF, as it seems!)
procedure TWICImage.SaveToClipboard(Clip: TSimpleClipboard; ImageFormat: TWICImageFormat; ClipboardFormat: uint32);
var
  OrgFmt: TGUID;
  Mem: TMemoryStream;
  Size: uint32;
  Src: PByte;
begin
  OrgFmt := FEncodingFormat;
  try

    self.ImageFormat := ImageFormat;

    Mem := TMemoryStream.Create;
    try
      self.SaveToStream(Mem);

      Src := Mem.Memory;
      Size := Mem.Size;

      if ImageFormat = wifBmp then begin
        // WIC writes a BITMAPFILEHEADER, as for a .bmp file:
        // https://learn.microsoft.com/en-us/windows/win32/gdi/bitmap-storage
        Assert((Size >= sizeof(BITMAPFILEHEADER) + sizeof(BITMAPINFOHEADER)) and (PWord(Src)^ = $4D42));

        // CF_DIB and CF_DIBV5 do not use the BITMAPFILEHEADER:
        dec(Size, sizeof(BITMAPFILEHEADER));
        inc(Src, sizeof(BITMAPFILEHEADER));

        if PBitmapInfoHeader(Src).biSize = sizeof(BITMAPV5HEADER) then begin
          TWICImage.MakeTransparentPixelsWhite(PBitmapV5Header(Src), Size);
          ClipboardFormat := CF_DIBV5;
        end
        else
          ClipboardFormat := CF_DIB;
      end;

      Clip.SetBytes(ClipboardFormat, Src^, Size);

    finally
      Mem.Free;
    end;

  finally
    FEncodingFormat := OrgFmt;
  end;
end;
{$endif}


// Loads a bitmap with 32bits/pixel from a memory buffer.
// Info: Description of a top-down bitmap with 32 bits/pixel.
// Pixels: Pointer to pixels, in the format used by Windows DIBs (each pixel is a RGBQUAD). The buffer size must be at
//   least Width x Height x 4 byte.
// AlphaFormat: Usage of the alpha channel in <Pixels>.
//
// Required values in <Info>:
//   Info.biBitCount: 32
//   Info.biCompression: BI_RGB
//   Info.biWidth: > 0
//   Info.biHeight: < 0
//
// https://gist.github.com/smourier/5b770d32043121d477a8079ef6be0995
procedure TWICImage.LoadFromMemory(const Info: TBitmapInfoHeader; Pixels: pointer; AlphaFormat: TAlphaFormat);
const
  PixelBytes = 4;
  PixelFormats: array [TAlphaFormat] of PGUID = (
    {afIgnored}       @GUID_WICPixelFormat32bppBGR,
    {afDefined}       @GUID_WICPixelFormat32bppBGRA,
    {afPremultiplied} @GUID_WICPixelFormat32bppPBGRA
  );
var
  Stride: uint32;
begin
  try
    self.MakeEmpty;

    if (Info.biBitCount <> PixelBytes * 8) or (Info.biCompression <> BI_RGB) or (Info.biWidth <= 0) or (Info.biHeight >= 0) then
      raise InvalidOperation('Graphic header values are invalid');

    FEncodingFormat := GUID_ContainerFormatBmp;

    Stride := Info.biWidth * PixelBytes;

    WicCheck(FImagingFactory.CreateBitmapFromMemory(
      Info.biWidth,
      -Info.biHeight,
      PixelFormats[AlphaFormat]^,
      Stride,
      Stride * uint32(-Info.biHeight),
      Pixels,
      FWicBitmap
    ));

    self.GetImageProps;
  finally
    self.Changed(self);
  end;
end;


function TWICImage.GetImageFormat: TWICImageFormat;
begin
  if IsEqualGUID(FEncodingFormat, GUID_ContainerFormatBmp)       then Result := wifBmp
  else if IsEqualGuid(FEncodingFormat, GUID_ContainerFormatIco)  then Result := wifIco
  else if IsEqualGuid(FEncodingFormat, GUID_ContainerFormatPng)  then Result := wifPng
  else if IsEqualGuid(FEncodingFormat, GUID_ContainerFormatJpeg) then Result := wifJpeg
  else if IsEqualGuid(FEncodingFormat, GUID_ContainerFormatTiff) then Result := wifTiff
  else if IsEqualGuid(FEncodingFormat, GUID_ContainerFormatGif)  then Result := wifGif
  else if IsEqualGuid(FEncodingFormat, GUID_ContainerFormatWmp)  then Result := wifWMPhoto
  else Result := wifOther;
end;


procedure TWICImage.SetImageFormat(const Value: TWICImageFormat);
var
  p: PGUID;
begin
  case Value of
  wifBmp:     p := @GUID_ContainerFormatBmp;
  wifIco:     p := @GUID_ContainerFormatIco;
  wifPng:     p := @GUID_ContainerFormatPng;
  wifJpeg:    p := @GUID_ContainerFormatJpeg;
  wifGif:     p := @GUID_ContainerFormatGif;
  wifTiff:    p := @GUID_ContainerFormatTiff;
  wifWMPhoto: p := @GUID_ContainerFormatWmp;
  else raise InvalidOperation('Not supported: wifOther');
  end;
  FEncodingFormat := p^;
end;


// Internal: Makes sure that FBitmap contains a representation matching the given parameters.
function TWICImage.RequireBitmap(Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt): IBitmap;
begin
  Assert(not self.Empty);

  if not Assigned(FBitmap) or (FBitmap.Rotation <> Rotation) or (FBitmap.BitmapFmt <> BitmapFmt) or (FBitmap.Width <> Width) or (FBitmap.Height <> Height) then begin
    // free the old first (could be huge):
    FBitmap := nil;
    FBitmap := TCacheBitmap.CreateFromWIC(FWicBitmap, FWithAlpha, Width, Height, Rotation, BitmapFmt);
  end;

  Result := FBitmap;
end;


{ TSvgImage }

procedure TSvgImage.MakeEmpty;
begin
  FSVG := nil;
  FBitmap := nil;
  FPixelSize.cx := 0;
  FPixelSize.cy := 0;
  FRotation := TRotation.r0;
end;


procedure TSvgImage.Assign(Source: TPersistent);
begin
  if Source = self then exit;

  if Source is TSvgImage then begin
    FSVG := TSvgImage(Source).FSVG;
    FBitmap := TSvgImage(Source).FBitmap;
    FPixelSize := TSvgImage(Source).FPixelSize;
    FRotation := TSvgImage(Source).FRotation;
    self.Changed(self);
    exit;
  end;

  // maybe Source.AssignTo could handle this:
  inherited;
end;


// If <Dest> is a TBitmap or a TWICImage, this scales the SVG image to the current width&height of the TSvgImage instance.
procedure TSvgImage.AssignTo(Dest: TPersistent);
var
  Pixels: pointer;
  Header: TBitmapInfoHeader;
begin
  Assert(Dest <> self);

  if self.Empty then begin
    Dest.Assign(nil);
    exit;
  end;

  if Dest is TBitmap then begin
    // For drawing on screen, premultiplied alpha is preferrable (expected by TransparentBlt).
    // For saving into a file or to the clipboard, straight alpha must be used.
    self.RequireBitmap(FPixelSize.cx, FPixelSize.cy, FRotation, bfPremultBGRA);
    FBitmap.AssignTo(TBitmap(Dest));
    exit;
  end;

  if Dest is TWICImage then begin
    self.RequireBitmap(FPixelSize.cx, FPixelSize.cy, FRotation, bfPremultBGRA);
    Pixels := FBitmap.GetData(Header);
    TWICImage(Dest).LoadFromMemory(Header, Pixels, afPremultiplied);
    exit;
  end;

  inherited;
end;


procedure TSvgImage.AssignSVG(SVG: ISVG);
begin
  self.MakeEmpty;
  FSVG := SVG;
  FPixelSize := FSVG.PixelSize;
  self.Changed(self);
end;


// Property Empty: Returns true if no image is loaded into this object.
function TSvgImage.GetEmpty: boolean;
begin
  Result := not Assigned(FSVG);
end;


function TSvgImage.GetWidth: integer;
begin
  Result := FPixelSize.cx;
end;


function TSvgImage.GetHeight: integer;
begin
  Result := FPixelSize.cy;
end;


procedure TSvgImage.SetWidth(Value: integer);
begin
  FPixelSize.cx := Value
end;


procedure TSvgImage.SetHeight(Value: integer);
begin
  FPixelSize.cy := Value
end;


// Property SupportsPartialTransparency: Returns true if the image format allows for transparency.
function TSvgImage.GetSupportsPartialTransparency: boolean;
begin
  Result := true;
end;


// Property Rotation: Controls drawing and behavior of SaveToStream/SaveToFile/SaveToClipboardFormat/Assign.
procedure TSvgImage.SetRotation(Value: TRotation);
begin
  if FRotation = Value then exit;

  if TCacheBitmap.IsOddRotation(Value) <> TCacheBitmap.IsOddRotation(FRotation) then
    SwapInt32(FPixelSize.cx, FPixelSize.cy);

  FRotation := Value;
end;


// Internal: Makes sure that FBitmap contains a representation matching the given parameters.
function TSvgImage.RequireBitmap(Width, Height: uint32; Rotation: TRotation; BitmapFmt: TBitmapFmt): TWICImage.IBitmap;
begin
  Assert(not self.Empty);

  if not Assigned(FBitmap) or (FBitmap.Rotation <> Rotation) or (FBitmap.BitmapFmt <> BitmapFmt) or (FBitmap.Width <> Width) or (FBitmap.Height <> Height) then begin
    // free the old first (could be huge):
    FBitmap := nil;
    FBitmap := TCacheBitmap.CreateFromSVG(FSVG, Width, Height, Rotation, BitmapFmt);
  end;

  Result := FBitmap;
end;


// Overrides TGraphic.Draw.
//
// Draws the image into <Canvas> strechted to <Rect> with the current opacity (Property Opacity).
procedure TSvgImage.Draw(Canvas: TCanvas; const Rect: TRect);
begin
  self.DrawTransparent(Canvas, Rect, 255);
end;


// Overrides TGraphic.DrawTransparent.
//
// In the context of SVG drawing, it addresses two issues:
// (a) Direct2D does not draw to printer DCs at all => Solution: rendering into an intermediate bitmap.
// (b) Drawing big SVGs takes time => Solution: caching the intermediate bitmap.
//
// Canvas: Destination of the rendering.
// Rect: Positon and size to draw the image to <Canvas>, in the Logical Units as currently set in <Canvas>.
// Opacity: Adds overall transparency to the drawn image (0 = fully transparent, 255 = draw original colors,
//   in-between = make everything transparent).
procedure TSvgImage.DrawTransparent(Canvas: TCanvas; const Rect: TRect; Opacity: byte);
begin
  if not self.Empty then
    TCacheBitmap.Draw(Canvas.Handle, Rect, Opacity, true, FRotation, self.RequireBitmap);
end;


// The stream must provide data in the .svg or a .svgz file format.
procedure TSvgImage.LoadFromStream(Stream: TStream);
begin
  try
    self.MakeEmpty;
    FSVG := SVGImage.CreateSVG(Stream);
    FPixelSize := FSVG.PixelSize;
  finally
    self.Changed(self);
  end;
end;


// Writes a newly created XML representation as .svgz file format.
// When Empty is true, nothing is written (like TBitmap).
procedure TSvgImage.SaveToStream(Stream: TStream);
begin
  if not self.Empty then
    FSVG.SaveToStream(Stream, true);
end;


// For the custom clipboard format 'Scalable Vector Graphics', <AData> should be a HGLOBAL for memory containing
// either the SVG format (UTF8-encoded XML) or the gzip-compressed SVGZ format.
procedure TSvgImage.LoadFromClipboardFormat(AFormat: Word; AData: THandle; APalette: HPALETTE);
var
  Mem: TStream;
  Ptr: pointer;
begin
  if AFormat <> Windows.RegisterClipboardFormat(self.ClipboardFmt) then exit;

  // GlobalLock will fail if AData is not a HGLOBAL or is zero:
  Ptr := Windows.GlobalLock(AData);
  if Ptr = nil then exit;
  try
    Mem := TMemoryStream.Create;
    try
      Mem.Write(Ptr^, Windows.GlobalSize(AData));
      Mem.Position := 0;
      self.LoadFromStream(Mem);
    finally
      Mem.Free;
    end;
  finally
    Windows.GlobalUnlock(AData)
  end;
end;


// Puts the SVG source (XML) into the clibboard, using 'Scalable Vector Graphics' as custom clipboard format. This
// is recognized by many programs.
//
// Assigns a HGLOBAL handle to <AData>, and a predefined or registered clipboard format identifier to <AFormat>.
// This is independent from TPicture.RegisterClipboardFormat.
procedure TSvgImage.SaveToClipboardFormat(var AFormat: Word; var AData: THandle; var APalette: HPALETTE);
var
  Mem: TMemoryStream;
  Ptr: pointer;
begin
  APalette := 0;
  AFormat := Windows.RegisterClipboardFormat(self.ClipboardFmt);

  Mem := TMemoryStream.Create;
  try
    if not self.Empty then
      FSVG.SaveToStream(Mem, false);

    AData := Windows.GlobalAlloc(GMEM_MOVEABLE, Mem.Size);
    Win32Check(AData <> 0);

    Ptr := Windows.GlobalLock(AData);
    Move(Mem.Memory^, Ptr^, Mem.Size);
    Windows.GlobalUnlock(AData);

  finally
    Mem.Free;
  end;
end;


{$ifdef SIMPLE_CLIPBOARD}

// transparent BMP: https://en.wikipedia.org/wiki/BMP_file_format
procedure TSvgImage.SaveToClipboard(Clip: TSimpleClipboard);

(*
  // content for CF_DIBV5: BITMAPV5HEADER followed by the pixels
  procedure _Put_DIBV5(Clip: TSimpleClipboard);
  const
    LCS_WINDOWS_COLOR_SPACE = $57696E20;	// string 'Win ' as little-endian uint32
    LCS_sRGB = $73524742;					// string 'sRGB' as little-endian uint32
    PixelBytes = 4;
    PixelMask: array [0..2] of DWORD;
  var
    bufs: array [0..2] of TSimpleClipboard.TBufDesc;
    HeaderV1: BITMAPINFOHEADER;
    HeaderV5: BITMAPV5HEADER;
    Pixels: PDWORD;
  begin
    Pixels := FBitmap.GetData(HeaderV1);

    Assert(HeaderV1.biSize = sizeof(HeaderV1));
    Assert(HeaderV1.biSizeImage = DWORD(HeaderV1.biWidth * -HeaderV1.biHeight * PixelBytes));
    Assert(HeaderV1.biBitCount = PixelBytes * 8);
    Assert(HeaderV1.biClrUsed = 0);
    Assert(sizeof(HeaderV5) mod PixelBytes = 0);

    // https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats
    // https://learn.microsoft.com/en-us/windows/win32/api/wingdi/ns-wingdi-bitmapv5header
    // https://en.wikipedia.org/wiki/BMP_file_format
    // https://forums.getpaint.net/topic/122848-pasting-dibv5-image/#comment-610904
    // https://github.com/dacap/clip/blob/5377679fd32f977b32b51d83e0fdc027adcdfe78/clip_win.cpp#L436
    // https://gist.github.com/mmozeiko/bd79c7d256eecd1eb89441f3e0a3ad17

    // works with transparency in Paint.NET, version 5.1.9
    FillChar(HeaderV5, sizeof(HeaderV5), 0);
    HeaderV5.bV5Size := sizeof(HeaderV5);
    HeaderV5.bV5Width := HeaderV1.biWidth;
    HeaderV5.bV5Height := HeaderV1.biHeight;
    HeaderV5.bV5Planes := 1;
    HeaderV5.bV5BitCount := PixelBytes * 8;
    HeaderV5.bV5Compression := BI_BITFIELDS;	// to support the alpha channel, by using bV5RedMask etc
    HeaderV5.bV5SizeImage := HeaderV1.biSizeImage;
    HeaderV5.bV5RedMask   := $00FF0000;			// pixel format is BGRA, A = Top-most
    HeaderV5.bV5GreenMask := $0000FF00;
    HeaderV5.bV5BlueMask  := $000000FF;
    HeaderV5.bV5AlphaMask := $FF000000;
    HeaderV5.bV5CSType := LCS_WINDOWS_COLOR_SPACE;
    HeaderV5.bV5Intent := LCS_GM_IMAGES;

    // analog to the DIBV5 format written by WIC:
    PixelMask[0] := $0000FF;
    PixelMask[1] := $00FF00;
    PixelMask[2] := $FF0000;

    bufs[0].Buffer := @HeaderV5;
    bufs[0].Size := sizeof(HeaderV5);

    bufs[1].Buffer := @PixelMask;
    bufs[1].Size := sizeof(PixelMask);

    bufs[2].Buffer := Pixels;
    bufs[2].Size := HeaderV1.biSizeImage;

    Clip.SetBytesGather(CF_DIBV5, bufs);
  end;
*)

  // content for PNG: a complete PNG file
  // https://gist.github.com/smourier/5b770d32043121d477a8079ef6be0995
  procedure _PutBitmapFmts(Clip: TSimpleClipboard);
  var
    pic: TWICImage;
  begin
    pic := TWICImage.Create;
    try
      pic.Assign(self);
      pic.SaveToClipboard(Clip, TWICImageFormat.wifPng, Clip.RegisterFormat('PNG'));
      pic.SaveToClipboard(Clip, TWICImageFormat.wifBmp, CF_DIBV5);
    finally
      pic.Free;
    end;
  end;

  // content for custom format 'Scalable Vector Graphics': SVG source code (XML) in UTF-8
  procedure _PutSVG(Clip: TSimpleClipboard);
  var
    Txt: UTF8String;
  begin
    Txt := FSVG.Text;
    Clip.SetBytes(Clip.RegisterFormat(self.ClipboardFmt), PAnsiChar(Txt)^, System.Length(Txt));
  end;

begin
  Clip.Open(true);
  try

    if not self.Empty then begin

      // (1) store as 'Scalable Vector Graphics', recognized by a number of programs (for example: MS Outlook, all MS Office programs, IncScape):

      _PutSVG(Clip);


      // (2) store as 'PNG', preserving color depth and transparency, recognized by many programs (for example: MS Outlook, all MS Office programs, MS Paint, Paint.NET):

      _PutBitmapFmts(Clip);

    end;

  finally
    Clip.Close;
  end;
end;
{$endif}


initialization
  TPicture.RegisterFileFormat('svg', TSvgImage.ClipboardFmt, TSvgImage);
  TPicture.RegisterFileFormat('svgz', TSvgImage.ClipboardFmt, TSvgImage);
finalization
  // must be done to prevent Access Violations when closing Delphi 12 with a design-time package containing
  // this unit:
  TPicture.UnregisterGraphicClass(TSvgImage);
end.
