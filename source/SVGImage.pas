unit SVGImage;

{
  Provides support for SVG images via Direct2D.

  ISVG:
  - Represents a SVG image as readonly resource.
  - Supports both the .svg and the .svgz format.
  - Is thread-safe, but Direct2D is serializing actions to some degree due to the usage of a single factory
    (which enables using the SVG resource in multiple threads).
  - As of now, the Direct2D SVG decoder does not support text elements.

  Direct2D does not require COM.

  Ideas from:
    https://github.com/EtheaDev/SVGIconImageList/blob/master/Source/D2DSVGFactory.pas

  Direct2D wrappers:
    Heavily corrected from https://github.com/CMCHTPC/DelphiDX12
}

{$include LibOptions.inc}
{$ScopedEnums on}

interface

uses
  Types,
  Windows,
  SysUtils,
  Classes,
  Graphics;

type
  ESVGException = class(EOSError);

  TRotation = (r0, r90, r180, r270);

  // Represents a SVG image as readonly and thread-safe resource.
  ISVG = interface
    // property support:
    function GetPixelSize: TSize;
    function GetSource: TByteDynArray;

    function CloneColorGraded(Color: TColor; Recursive: boolean): ISVG;
    procedure GetPixels(const Header: TBitmapInfoHeader; Pixels: pointer; AlphaFormat: TAlphaFormat; Rotation: TRotation; Background: TColor);

    property PixelSize: TSize read GetPixelSize;
    property Source: TByteDynArray read GetSource;
  end;

function CreateSVG(const Source: TByteDynArray): ISVG;

implementation

uses
  ActiveX,
  DX12.DCommon,
  DX12.DXGI,
  DX12.D2D1,
  DX12.D2D1_3,
  DX12.D2D1SVG;

const
  MSG_NO_SVG_SUPPORT = 'Windows SVG support is not available: ';
  MSG_PARSING_SVG_TEXT = 'Error parsing SVG text: ';
  MSG_INVALID_DIMENSIONS  = 'SVG file contains no viewbox or invalid dimensions';

type

  // https://learn.microsoft.com/en-us/windows/win32/Direct2D/multi-threaded-direct2d-apps#developing-thread-safe-direct2d-apps-with-minimal-direct3d-or-dxgi-calls
  // https://learn.microsoft.com/en-us/windows/win32/direct2d/server-side-rendering-overview
  // * Direct2D resources (here: ID2D1SvgDocument) are bound to the ID2D1RenderTarget (hardware) or to the factory (software)
  //   used to create them.
  // * A ID2D1RenderTarget instance cannot be used in parallel by threads, as it contains state (being bound to some
  //   target, recording the drawing operations, and so on).
  // * Creating a single-threaded factory for each image is too slow, and prevents sharing between multiple threads
  //   (TSvgImage.Assign duplicates the ISVG reference!).
  //
  // To have real parallel threading, explicit thread management would be necessary, which is a no-go for general-purpose
  // TGraphic images (GUI usage, printing usage).
  // To be able to reuse the ID2D1SvgDocument with temporary render targets as needed, we use one single factory (created
  // for multi-threading) and software rendering. This scales not too well with multiple CPU cores, but allows to use
  // the ID2D1SvgDocument from any thread.

  TSVG = class sealed(TInterfacedObject, ISVG)
  strict private
    FSvgDoc: ID2D1SvgDocument;	// Direct2D resource: with software rendering, it is bound to the factory and not to the target
    FSource: TByteDynArray;		// content of SVG or SGVZ source file
    FWidth: single;				// viewport width, in pixels (the SVG view box width is mapped to this on drawing)
    FHeight: single;			// viewport height, in pixels (the SVG view box height is mapped to this on drawing)

    class procedure RecolorTree(const Element: ID2D1SvgElement; const NewColor: TD2D1_COLOR_F; Recursive: boolean); static;

    class var
      FFactory: ID2D1Factory;
      FDeviceCtx: ID2D1DeviceContext5;	// used only for calling CreateSvgDocument(), CreateCompatibleRenderTarget() and CreateBitmap()
  private
    //>> ISVG
    function GetPixelSize: TSize;
    function GetSource: TByteDynArray;

    function CloneColorGraded(Color: TColor; Recursive: boolean): ISVG;
    procedure GetPixels(const Header: TBitmapInfoHeader; Pixels: pointer; AlphaFormat: TAlphaFormat; Rotation: TRotation; Background: TColor);
    //<< ISVG
  public
    constructor Create(const Source: TByteDynArray);
  end;


  TReadMemoryStream = class sealed (TStream)
  private
    FPosition: Int64;
    FSize: NativeInt;
    FMemory: TByteDynArray;
  public
    constructor Create(const Mem: TByteDynArray);
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;


function CreateSvgException(Err: DWORD; const Ctx: string): ESVGException;
begin
  Result := ESVGException.Create(Ctx + SysUtils.SysErrorMessage(Err));
  Result.ErrorCode := Err;
end;


procedure ChkHRes(Result: HResult);
begin
  if not ActiveX.Succeeded(Result) then
    raise CreateSvgException(DWORD(Result), '');
end;


procedure ChkHResCtx(Result: HResult; const Ctx: string);
begin
  if not ActiveX.Succeeded(Result) then
    raise CreateSvgException(DWORD(Result), Ctx);
end;


{ TReadMemoryStream }

constructor TReadMemoryStream.Create(const Mem: TByteDynArray);
begin
  inherited Create;
  FMemory := Mem;
  FSize := System.Length(Mem);
end;


function TReadMemoryStream.Read(var Buffer; Count: Longint): Longint;
begin
  if (FPosition >= FSize) or (Count <= 0) then exit(0);
  if Count > FSize - FPosition then Count := FSize - FPosition;
  System.Move(FMemory[FPosition], Buffer, Count);
  inc(FPosition, Count);
  Result := Count;
end;


function TReadMemoryStream.Write(const Buffer; Count: Longint): Longint;
begin
  raise ENotImplemented.Create('Write');
end;


function TReadMemoryStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  case Origin of
  TSeekOrigin.soBeginning: Result := Offset;
  TSeekOrigin.soCurrent:   Result := FPosition + Offset;
  else                     Result := FSize + Offset;
  end;
  if Result < 0 then Result := 0;
  FPosition := Result;
end;


{ TSVG }

constructor TSVG.Create(const Source: TByteDynArray);

  // Using Direct2D for server-side rendering: https://learn.microsoft.com/en-us/windows/win32/direct2d/server-side-rendering-overview
  // https://learn.microsoft.com/en-us/windows/win32/direct2d/resources-and-resource-domains:
  // "Except for render targets, all the resources created by a factory are device-independent. A render target is a device-dependent resource."
  // D2D1_RENDER_TARGET_TYPE_SOFTWARE: Using "hardware" would bind the SVG object to the specific render target (instead
  // of to the factory), and is also slower.
  // https://learn.microsoft.com/en-us/windows/win32/direct2d/supported-pixel-formats-and-alpha-modes#supported-formats-for-compatible-render-target
  procedure _CreateFactory;
  const
    TargetProps: DX12.D2D1.TD2D1_RENDER_TARGET_PROPERTIES = (
      _type: D2D1_RENDER_TARGET_TYPE_SOFTWARE;
      pixelFormat: (format: DX12.DXGI.DXGI_FORMAT_B8G8R8A8_UNORM; alphaMode: DX12.DCommon.D2D1_ALPHA_MODE_PREMULTIPLIED);
      dpiX: 0;
      dpiY: 0;
      usage: D2D1_RENDER_TARGET_USAGE_GDI_COMPATIBLE;
      minLevel: D2D1_FEATURE_LEVEL_DEFAULT
    );
    Options: DX12.D2D1.TD2D1_FACTORY_OPTIONS = (debugLevel: {$ifopt C+} D2D1_DEBUG_LEVEL_INFORMATION {$else} D2D1_DEBUG_LEVEL_NONE {$endif});
  var
    TmpFactory: ID2D1Factory;
    TmpRT: ID2D1DCRenderTarget;
    TmpDC: ID2D1DeviceContext5;
  begin
    if FFactory = nil then begin
      ChkHRes(DX12.D2D1.D2D1CreateFactory(D2D1_FACTORY_TYPE_MULTI_THREADED, IID_ID2D1Factory, @Options, TmpFactory));
      if Windows.InterlockedCompareExchangePointer(pointer(FFactory), pointer(TmpFactory), nil) = nil then
        pointer(TmpFactory) := nil;
    end;

    if FDeviceCtx = nil then begin
      ChkHRes(FFactory.CreateDCRenderTarget(TargetProps, TmpRT));
      ChkHResCtx(TmpRT.QueryInterface(ID2D1DeviceContext5, TmpDC), MSG_NO_SVG_SUPPORT);
      if Windows.InterlockedCompareExchangePointer(pointer(FDeviceCtx), pointer(TmpDC), nil) = nil then
        pointer(TmpDC) := nil;
    end;
  end;

var
  Str: ActiveX.IStream;
  Root: ID2D1SvgElement;
  ViewBox: TD2D1_SVG_VIEWBOX;
begin
  inherited Create;
  FSource := Source;

  _CreateFactory;

  // need to store the interface, as CreateSvgDocument() does no ref-counting and therefore never call IUnknown.Release:
//  Str := TMyMemoryStream.CreateReadonly(pointer(FSource), System.Length(FSource));
  Str := TStreamAdapter.Create(TReadMemoryStream.Create(FSource), soOwned);

  // parse the XML text:
  ChkHResCtx(FDeviceCtx.CreateSvgDocument(Str, DX12.D2D1.SizeF(100, 100), FSvgDoc), MSG_PARSING_SVG_TEXT);

  FSvgDoc.GetRoot(Root);

  // SVG contains explicit "width" and "height" and/or a "viewBox" (http://tavmjong.free.fr/INKSCAPE/MANUAL/html/Web-SVG-Positioning.html).
  // First try to use "width" and "height", and "viewbox" only as a fallback; otherwise some (badly designed) images are cropped:
  if ActiveX.Failed(Root.GetAttributeValue('width', D2D1_SVG_ATTRIBUTE_POD_TYPE_FLOAT, PByte(@FWidth), sizeof(FWidth)))
  or ActiveX.Failed(Root.GetAttributeValue('height', D2D1_SVG_ATTRIBUTE_POD_TYPE_FLOAT, PByte(@FHeight), sizeof(FHeight)))
  then begin
    ChkHResCtx(Root.GetAttributeValue('viewBox', D2D1_SVG_ATTRIBUTE_POD_TYPE_VIEWBOX, PByte(@ViewBox), sizeof(ViewBox)), MSG_INVALID_DIMENSIONS);
    FWidth := ViewBox.Width;
    FHeight := ViewBox.Height;
  end;

  if (FWidth <= 0) or (FHeight <= 0) then
    raise CreateSvgException(ERROR_INVALID_PARAMETER, MSG_INVALID_DIMENSIONS);

  // set the "viewport" the same as the designed dimensions of the image:
  ChkHRes(FSvgDoc.SetViewportSize(DX12.D2D1.SizeF(FWidth, FHeight)));
end;


// Creates a color-graded copy. Use clNone for a 1:1 copy, use clWhite to grey-scale.
// The color-grading only changes the Direct2D-internal representation; it is not saved by SaveToStream etc.
function TSVG.CloneColorGraded(Color: TColor; Recursive: boolean): ISVG;
var
  tmp: TSVG;
  Root: ID2D1SvgElement;
  NewColor: TD2D1_COLOR_F;
begin
  tmp := TSVG.Create(FSource);
  // assign immediately, to make the allocation exception-safe:
  Result := tmp;

  if Color <> clNone then begin
    NewColor.Init(Graphics.ColorToRGB(Color));
    tmp.FSvgDoc.GetRoot(Root);
    TSVG.RecolorTree(Root, NewColor, Recursive);
  end;
end;


function TSVG.GetPixelSize: TSize;
begin
  Result.cx := System.Round(FWidth);
  Result.cy := System.Round(FHeight);
end;


function TSVG.GetSource: TByteDynArray;
begin
  Result := FSource;
end;


// Only for premultiplied bitmaps: Removes the transparency by adding white. Uses SSE3 instructions.
// Cannot be local: In x64, a hidden parameter is then added, but not in x86!
procedure _AddWhite(PixOld, PixNew: PRGBQuad; Count: uint32);
const
  Mask: array [0..3] of uint32 = ($03030303, $07070707, $0B0B0B0B, $0F0F0F0F);
asm
  // 32bit: EAX = PixOld, EDX = PixNew, ECX = Count (first 3 integer parameters: EAX, EDX, ECX)
  // 64bit: RCX = PixOld, RDX = PixNew, R8d = Count  (first 4 integer parameters: RCX, RDX, R8, R9 / XMM0..3; RAX+R10+R11+XMM4+XMM5 can be freely used)

  {$if sizeof(pointer) = 8}

  MOVDQU XMM0, Mask             // load shuffle indexes (4 x 4 bytes)

  JMP @@2
@@1:
  // 4 pixel/loop, nearly always on aligned addresses in RCX and RDX
  MOVDQU XMM1, [RCX]            // load 128 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVDQU [RDX], XMM1            // store 128 bit
  ADD RCX, 16
  ADD RDX, 16
@@2:
  SUB R8, 4
  JNC @@1

  ADD R8, 4                     // undo last SUB

  JMP @@4
@@3:
  // 1 pixel/loop, backwards
  MOVD XMM1, [RCX + R8 * 4]     // load 32 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVD [RDX + R8 * 4], XMM1     // store 32 bit
@@4:
  SUB R8, 1
  JNC @@3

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
  MOVDQU [EDX], XMM1            // store 128 bit
  ADD EAX, 16
  ADD EDX, 16
@@2:
  SUB ECX, 4
  JNC @@1

  ADD ECX, 4                    // undo last SUB

  JMP @@4
@@3:
  // 1 pixel/loop, backwards
  MOVD XMM1, [EAX + ECX * 4]    // load 32 bit
  PCMPEQD XMM2, XMM2            // all 128 bits := 1
  PXOR XMM2, XMM1               // XMM2 := not XMM1 (alpha := 255 - alpha)
  PSHUFB  XMM2, XMM0            // broadcasts byte 3, 7, 11, and 15 across their 32-bit lanes (SSSE3)
  PADDUSB XMM1, XMM2		    // saturated addition per byte, sets also Alpha to 255
  MOVD [EDX + ECX * 4], XMM1    // store 32 bit
@@4:
  SUB ECX, 1
  JNC @@3

  {$ifend}
end;


var
  cnt: int32 = 0;

// For debugging: Saves Header+Pixels as a .bmp file.
procedure _SaveBM(const Header: TBitmapInfoHeader; Pixels: PRGBQuad; AlphaFormat: TAlphaFormat);
var
  s: TStream;
  FH: TBitmapFileHeader;
  OpaquePixels: PRGBQuad;
begin
  Windows.ZeroMemory(@FH, sizeof(FH));
  FH.bfType := $4D42;   // 'BM'
  FH.bfOffBits := sizeof(FH) + sizeof(Header);
  FH.bfSize := FH.bfOffBits + Header.biSizeImage;

  inc(cnt);
  s := TFileStream.Create(Format('%.4d.bmp', [cnt]), fmCreate, fmShareDenyNone);
  s.Write(FH, sizeof(FH));
  s.Write(Header, sizeof(Header));

  if AlphaFormat = TAlphaFormat.afPremultiplied then begin

    // convert pre-multiplied to straight ARGB, by replacing transparence with white backgroud
    GetMem(OpaquePixels, Header.biSizeImage);
    try
      _AddWhite(Pixels, OpaquePixels, Header.biWidth * -Header.biHeight);
      s.Write(OpaquePixels^, Header.biSizeImage);
    finally
      FreeMem(OpaquePixels);
    end;

  end
  else begin
    s.Write(Pixels^, Header.biSizeImage);
  end;

  s.Free;
end;


// Creates a bitmap according to <Header, AlphaFormat, Rotation, Background> and places it in <Pixels>.
procedure TSVG.GetPixels(const Header: TBitmapInfoHeader; Pixels: pointer; AlphaFormat: TAlphaFormat; Rotation: TRotation; Background: TColor);
const
  PixelFmts: array [TAlphaFormat] of TD2D1_PIXEL_FORMAT = (
    (format: DX12.DXGI.DXGI_FORMAT_B8G8R8A8_UNORM; alphaMode: D2D1_ALPHA_MODE_IGNORE),
    (format: DX12.DXGI.DXGI_FORMAT_B8G8R8A8_UNORM; alphaMode: D2D1_ALPHA_MODE_STRAIGHT),
    (format: DX12.DXGI.DXGI_FORMAT_B8G8R8A8_UNORM; alphaMode: D2D1_ALPHA_MODE_PREMULTIPLIED)
  );
  Angles: array [TRotation] of uint16 = (0, 90, 180, 270);
var
  Size: TD2D_SIZE_U;
  Offset: TD2D_SIZE_U;
  Matrix: TD2D_MATRIX_3X2_F;
  BackColor: TD3DCOLORVALUE;
  RT: ID2D1BitmapRenderTarget;
  BitmapProps: TD2D1_BITMAP_PROPERTIES1;
  BM: ID2D1Bitmap1;
  Map: DX12.D2D1.TD2D1_MAPPED_RECT;
begin
  Assert(Assigned(FSvgDoc));
  Assert((Header.biBitCount = 32) and (Header.biWidth > 0) and (Header.biHeight < 0));

  // D2D1_BITMAP_OPTIONS_CANNOT_DRAW: "the bitmap will never be sampled as a texture input"
  Windows.ZeroMemory(@BitmapProps, sizeof(BitmapProps));
  BitmapProps.pixelFormat := PixelFmts[AlphaFormat];
  BitmapProps.bitmapOptions := TD2D1_BITMAP_OPTIONS(ord(D2D1_BITMAP_OPTIONS_CPU_READ) or ord(D2D1_BITMAP_OPTIONS_CANNOT_DRAW));

  Size.Width := Header.biWidth;
  Size.Height := -Header.biHeight;

  Offset.Height := 0;
  Offset.Width := 0;

  case Rotation of
  TRotation.r90:  Offset.Width := Size.Width;
  TRotation.r180: Offset := Size;
  TRotation.r270: Offset.Height := Size.Height;
  end;

  // scale => rotate => shift

  // after rotation, the width and height of the SVG image should be [Size.cx, Size.cy]:
  if  Rotation in [TRotation.r0, TRotation.r180] then
    Matrix := TD2D_MATRIX_3X2_F.Scale(Size.Width / FWidth, Size.Height / FHeight)
  else
    Matrix := TD2D_MATRIX_3X2_F.Scale(Size.Width / FHeight, Size.Height / FWidth);

  Matrix := Matrix * TD2D_MATRIX_3X2_F.Rotation(Angles[Rotation]);

  // shift to compensate for rotating the image around the top-left corner:
  Matrix := Matrix * TD2D_MATRIX_3X2_F.Translation(Offset.Width, Offset.Height);

  // Generally: It *might* be faster to use CreateWicBitmapRenderTarget() to draw directly into a WiC bitmap, created
  // via wicFactory->CreateBitmap(), and then use WIC bitmaps as cached bitmaps in WindowsImaging.pas. This would avoid
  // the memory copy from Direct2D to the <Pixels> memory, as also the explicit management for this memory.

  // create a render target to record drawing commands:
  ChkHRes(FDeviceCtx.CreateCompatibleRenderTarget(
      nil,						// requested size of the target in DIP
      @Size,					// requested size of the render target in pixels
      @BitmapProps.pixelFormat,	// desired pixel format. The format must be compatible with the parent render target type.
      D2D1_COMPATIBLE_RENDER_TARGET_OPTIONS_NONE,
      RT
  ));

  RT.BeginDraw;

  if Background = clNone then
    // initialize wwith 100% transparent white (not premultiplied):
    BackColor.Init(255, 255, 255, 0)
  else
    // initialize wwith 100% opaque color (not premultiplied):
    BackColor.Init(Graphics.ColorToRGB(Background));

  // https://learn.microsoft.com/en-us/windows/win32/direct2d/id2d1rendertarget-clear
  // "If the render target's alpha mode is D2D1_ALPHA_MODE_IGNORE, the alpha channel of clearColor is ignored and replaced with 1.0f (fully opaque)."
  // "Direct2D interprets the clearColor as straight alpha (not premultiplied)."
  RT.Clear(@BackColor);

  RT.SetTransform(Matrix);
  (RT as ID2D1DeviceContext5).DrawSvgDocument(FSvgDoc);

  // EndDraw returning D2DERR_RECREATE_TARGET: probably not possible with D2D1_RENDER_TARGET_TYPE_SOFTWARE.
  ChkHRes(RT.EndDraw);

  // create an empty bitmap:
  ChkHRes(FDeviceCtx.CreateBitmap(Size, nil, 0, BitmapProps, BM));

  // execute the drawing commands in the render target at the bitmap:
  ChkHRes(BM.CopyFromRenderTarget(nil, RT, nil));

  // copy the pixels from the Direct2D bitmap to Pixels:
  ChkHRes(BM.Map(D2D1_MAP_OPTIONS_READ, Map));
  Assert(Map.pitch = uint32(Header.biWidth) * 4);
  System.Move(Map.bits^, Pixels^, Header.biSizeImage);
  ChkHRes(BM.Unmap);

  //_SaveBM(Header, Pixels, AlphaFormat);
end;


// Color-grades <Element>, and optionally all its children.
class procedure TSVG.RecolorTree(const Element: ID2D1SvgElement; const NewColor: TD2D1_COLOR_F; Recursive: boolean);

  function _CanChangeColor(const Elem: ID2D1SvgElement; Attr: PWideChar): boolean;
  var
    IsInherited: BOOL;
    Name: array [0..7] of WideChar; // must be able to store '#112233'#0
  begin
    // If the value string in XML is "none" or "url(#linearGradient9982)" instead of '#112233', the color cannot be changed.
    // What about rgb(r,b,g)?
    Result := Elem.IsAttributeSpecified(Attr, @IsInherited)
      and not IsInherited
      and ActiveX.Succeeded(Elem.GetAttributeValue(Attr, D2D1_SVG_ATTRIBUTE_STRING_TYPE_SVG, Name, System.Length(Name)))
      and (Name[0] = '#');
  end;

  procedure _RecolorAttr(const Elem: ID2D1SvgElement; Attr: PWideChar; const NewColor: TD2D1_COLOR_F);
  var
    Lum: single;
    Color: TD2D1_COLOR_F;
  begin
    if _CanChangeColor(Elem, Attr) then begin
      ChkHRes(Elem.GetAttributeValue(Attr, D2D1_SVG_ATTRIBUTE_POD_TYPE_COLOR, PByte(@Color), sizeof(Color)));

      // create a shade of <NewColor> with equivalent brightness:
      // get the luminance according to https://www.w3.org/TR/AERT/#color-contrast
      Lum  := 0.299 * Color.R + 0.587 * Color.G + 0.114 * Color.B;
      Color.r := NewColor.r * Lum;
      Color.g := NewColor.g * Lum;
      Color.b := NewColor.b * Lum;

      ChkHRes(Elem.SetAttributeValue(Attr, D2D1_SVG_ATTRIBUTE_POD_TYPE_COLOR, PByte(@Color), sizeof(Color)));
    end;
  end;

  procedure _RecolorElem(const Elem: ID2D1SvgElement; const NewColor: TD2D1_COLOR_F);
  begin
    _RecolorAttr(Elem, 'color', NewColor);
    _RecolorAttr(Elem, 'fill', NewColor);
    _RecolorAttr(Elem, 'stroke', NewColor);
    _RecolorAttr(Elem, 'stop-color', NewColor);
  end;

var
  Child, NextChild: ID2D1SvgElement;
begin
  _RecolorElem(Element, NewColor);

  if Recursive then begin
    Element.GetFirstChild(Child);
    while Assigned(Child) do begin
      RecolorTree(Child, NewColor, true);
      Element.GetNextChild(Child, NextChild);
      Child := NextChild;
    end;
  end;
end;


function CreateSVG(const Source: TByteDynArray): ISVG;
begin
  Result := TSVG.Create(Source);
end;

end.
