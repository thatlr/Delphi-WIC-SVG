object fMainForm: TfMainForm
  Left = 344
  Top = 432
  Caption = 'TSvgImage & TWICImage Test'
  ClientHeight = 347
  ClientWidth = 524
  Color = clInfoBk
  Constraints.MinHeight = 200
  Constraints.MinWidth = 250
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -11
  Font.Name = 'Tahoma'
  Font.Style = []
  OldCreateOrder = False
  Scaled = False
  OnCreate = FormCreate
  PixelsPerInch = 96
  TextHeight = 13
  object cBottomSvgImage: TImage
    Left = 0
    Top = 123
    Width = 524
    Height = 224
    Align = alClient
    Center = True
    Stretch = True
    ExplicitLeft = 20
    ExplicitTop = 128
    ExplicitWidth = 105
    ExplicitHeight = 105
  end
  object cSplitter: TSplitter
    Left = 0
    Top = 120
    Width = 524
    Height = 3
    Cursor = crVSplit
    Align = alTop
    AutoSnap = False
    Color = clHotLight
    ParentColor = False
    ResizeStyle = rsUpdate
    ExplicitTop = 105
    ExplicitWidth = 242
  end
  object cTopPanel: TPanel
    Left = 0
    Top = 0
    Width = 524
    Height = 120
    Align = alTop
    BevelOuter = bvNone
    Ctl3D = True
    ParentCtl3D = False
    TabOrder = 0
    DesignSize = (
      524
      120)
    object cSvgImage: TImage
      Left = 0
      Top = 0
      Width = 120
      Height = 120
      Align = alLeft
      Center = True
      Proportional = True
      Stretch = True
    end
    object cMiddleImage: TImage
      Left = 120
      Top = 0
      Width = 284
      Height = 120
      Align = alClient
      Center = True
      Stretch = True
      ExplicitLeft = 105
      ExplicitWidth = 416
      ExplicitHeight = 105
    end
    object cBmpImage: TImage
      Left = 404
      Top = 0
      Width = 120
      Height = 120
      Align = alRight
      Center = True
      Proportional = True
      Stretch = True
      ExplicitLeft = 419
    end
    object lblSvgImage: TLabel
      Left = 0
      Top = 95
      Width = 120
      Height = 13
      Alignment = taCenter
      Anchors = [akLeft, akBottom]
      AutoSize = False
      Caption = 'SVG'
      ShowAccelChar = False
    end
    object lblBmpImage: TLabel
      Left = 404
      Top = 95
      Width = 120
      Height = 13
      Alignment = taCenter
      Anchors = [akRight, akBottom]
      AutoSize = False
      Caption = 'BMP'
      ShowAccelChar = False
    end
    object lblImgProps: TLabel
      Left = 404
      Top = 107
      Width = 120
      Height = 13
      Alignment = taCenter
      Anchors = [akRight, akBottom]
      AutoSize = False
      Caption = 'Props'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -9
      Font.Name = 'Tahoma'
      Font.Style = []
      ParentFont = False
      ShowAccelChar = False
    end
    object btCopySvg: TButton
      Left = 10
      Top = 4
      Width = 100
      Height = 23
      Caption = 'Copy to clipboard'
      TabOrder = 0
      OnClick = btCopySvgClick
    end
    object btCopyBmp: TButton
      Left = 414
      Top = 4
      Width = 100
      Height = 23
      Anchors = [akTop, akRight]
      Caption = 'Copy to clipboard'
      TabOrder = 1
      OnClick = btCopyBmpClick
    end
  end
  object cTimer: TTimer
    Enabled = False
    OnTimer = cTimerTimer
    Left = 484
    Top = 44
  end
end
