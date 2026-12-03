unit MainForm;

{
  The form can only be loaded with the SVG image, if a design-time package is registered in the IDE which contains
  TSvgImage (WindowsImage.pas).
}

{$include CompilerOptions.inc}

interface

uses
  Classes, Graphics, Controls, Forms, StdCtrls, ExtCtrls, WindowsImaging;

type
  TfMainForm = class(TForm)
    cBottomSvgImage: TImage;
    cTopPanel: TPanel;
    cSvgImage: TImage;
    cMiddleImage: TImage;
    cSplitter: TSplitter;
    btCopySvg: TButton;
    cBmpImage: TImage;
    btCopyBmp: TButton;
    lblSvgImage: TLabel;
    lblBmpImage: TLabel;
    lblImgProps: TLabel;
    cTimer: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure btCopySvgClick(Sender: TObject);
    procedure btCopyBmpClick(Sender: TObject);
    procedure cTimerTimer(Sender: TObject);
  private
    procedure CopyToClipboard(Image: TGraphic);
  end;

var
  fMainForm: TfMainForm;

{############################################################################}
implementation
{############################################################################}

{$R *.dfm}

uses
  Windows,
  SysUtils,
  Clipbrd;


procedure TfMainForm.FormCreate(Sender: TObject);
var
  tmp: TWICImage;
  Stream: TStream;
begin
  if cSvgImage.Picture.Graphic = nil then begin
	Application.MessageBox('Missing image in cSvgImage', nil);
	Application.Terminate;
	exit;
  end;

  tmp := TWICImage.Create;
  try
    //tmp.LoadFromFile('..\BMP-32bppBGRA.bmp');
    //tmp.LoadFromFile('..\BMP-256-colors.bmp');

    // TSvgImage.Width and Height are used to create the bitmap in the following Assign():
	cSvgImage.Picture.Graphic.SetSize(cBmpImage.ClientWidth, cBmpImage.ClientHeight);

    // this conversion will produce a bitmap, as this is the native format for any kind of pixel image:
    tmp.Assign(cSvgImage.Picture.Graphic);
    tmp.Rotation := TRotation.r90;

    // DIBV5 bmp files can be read with transparency by MS Office products, Paint, Paint.NET, VisualStudio 2022, but not
    // by LibreOffice:
    tmp.SaveToFile('..\32bpp-BGRA-DIV5.bmp');

    lblImgProps.Caption := Format('%u bit/pixel alpha=%u', [tmp.BitsPerPixel, ord(tmp.WithAlpha)]);

    cBmpImage.Picture.Assign(tmp);
  finally
    tmp.Free;
  end;

  Stream := TFileStream.Create('..\Chessboard.svgz', fmCreate, fmShareDenyWrite);
  (cMiddleImage.Picture.Graphic as TSvgImage).SaveToStream(Stream);
  Stream.Free;

  cTimer.Enabled := true;
end;


// Rotate the content of cSvgImage and cBmpImage clockwise every second.
procedure TfMainForm.cTimerTimer(Sender: TObject);
var
  WicImg: TWICImage;
  SvgImg: TSvgImage;
begin
  SvgImg := cSvgImage.Picture.Graphic as TSvgImage;
  SvgImg.Rotation := TRotation((ord(SvgImg.Rotation) + 1) mod 4);

  WicImg := cBmpImage.Picture.Graphic as TWICImage;
  WicImg.Rotation := TRotation((ord(WicImg.Rotation) + 1) mod 4);

  // TImage.Invalidate() would not erease the background, so we do it on the TPanel:
  cTopPanel.Invalidate;
end;


// Add <Image> to the clipboard, using the format it currently contains.
procedure TfMainForm.CopyToClipboard(Image: TGraphic);
var
  Fmt: Word;
  Data: THandle;
  Palette: HPALETTE;
begin
  // Assign, SaveToClipboardFormat, SaveToStream and SaveToFile all do not allow to select a format (for example, .SVG
  // vs. .SVGZ) or to select properties like color depth or transparency handling.
  // Therefore, TWICImage has the ImageFormat property which controls the format to be used with this methods.
  Image.SaveToClipboardFormat(Fmt, Data, Palette);
  Clipboard.SetAsHandle(Fmt, Data);
end;


// Put it as SVG to the clipboard. All recent MS Office applications including Outlook are able to paste this as a
// vector graphic.
procedure TfMainForm.btCopySvgClick(Sender: TObject);
begin
  self.CopyToClipboard(cSvgImage.Picture.Graphic);
end;


// Put two different formats in the clipboard. Most apps will show you these when chosing "Insert content". Other apps
// (like LibreOffice) will show only "Bitmap", but internally use a priority list to chose from the offered formats:
// In LibreOffice, PNG will win over BMP.
procedure TfMainForm.btCopyBmpClick(Sender: TObject);
begin
  Clipboard.Open;
  Clipboard.Clear;

  // Put a BMP image into the clipboard.
  // If the original BMP supports transparency, the clipboard format CF_DIBV5 is used which supports transparency.
  // At least Paint.NET and VisualStudio 2022 are fully supporting this, but most other applications will paste it
  // with a white background, and missing the anti-aliasing effect on edges that would happen if it would be properly
  // blended with the background.
  (cBmpImage.Picture.Graphic as TWICImage).ImageFormat := wifBmp;
  self.CopyToClipboard(cBmpImage.Picture.Graphic);

  // Put a PNG image into the clipboard.
  // This is fully supported by most apps, including transparency, and is also a lot smaller in many cases.
  (cBmpImage.Picture.Graphic as TWICImage).ImageFormat := wifPng;
  self.CopyToClipboard(cBmpImage.Picture.Graphic);

  Clipboard.Close;
end;

end.
